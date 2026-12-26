"""CGIP worker: SQS -> MobileNetV2 inference + Grad-CAM -> S3 -> DynamoDB -> CloudWatch."""
import io
import json
import os
import time
from datetime import datetime, timezone
from decimal import Decimal

import boto3
import numpy as np
import torch
import torchvision.models as models
import torchvision.transforms as T
from PIL import Image

# ---------- Config from env ----------
QUEUE_URL = os.environ["QUEUE_URL"]
UPLOADS_BUCKET = os.environ["UPLOADS_BUCKET"]
RESULTS_BUCKET = os.environ["RESULTS_BUCKET"]
JOBS_TABLE = os.environ["JOBS_TABLE"]
QUOTAS_TABLE = os.environ["QUOTAS_TABLE"]

# Fargate ap-south-1 pricing (USD per second, 1 vCPU / 2 GB task)
VCPU_PRICE_PER_SEC = float(os.environ.get("VCPU_PRICE_PER_SEC", "0.00001293"))
GB_PRICE_PER_SEC = float(os.environ.get("GB_PRICE_PER_SEC", "0.00000142"))
TASK_VCPU = float(os.environ.get("TASK_VCPU", "1.0"))
TASK_GB = float(os.environ.get("TASK_GB", "2.0"))

# ---------- Clients ----------
sqs = boto3.client("sqs")
s3 = boto3.client("s3")
ddb = boto3.resource("dynamodb").Table(JOBS_TABLE)
ddb_quotas = boto3.resource("dynamodb").Table(QUOTAS_TABLE)
cw = boto3.client("cloudwatch")


# ---------- Grad-CAM ----------
class GradCAM:
    def __init__(self, model, target_layer):
        self.model = model
        self.activations = None
        self.gradients = None
        target_layer.register_forward_hook(self._save_activation)
        target_layer.register_full_backward_hook(self._save_gradient)

    def _save_activation(self, module, input, output):
        self.activations = output.detach()

    def _save_gradient(self, module, grad_input, grad_output):
        self.gradients = grad_output[0].detach()

    def generate(self, input_tensor, class_idx):
        self.model.zero_grad()
        output = self.model(input_tensor)
        score = output[0, class_idx]
        score.backward()
        weights = self.gradients.mean(dim=(2, 3), keepdim=True)
        cam = (weights * self.activations).sum(dim=1, keepdim=True)
        cam = torch.relu(cam)
        cam = cam - cam.min()
        cam = cam / (cam.max() + 1e-8)
        return cam.squeeze().cpu().numpy()


def load_model():
    model = models.mobilenet_v2(weights=models.MobileNet_V2_Weights.IMAGENET1K_V1)
    model.eval()
    preprocess = T.Compose([
        T.Resize(256),
        T.CenterCrop(224),
        T.ToTensor(),
        T.Normalize(mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225]),
    ])
    return model, preprocess


def overlay_cam(image, cam):
    cam_img = Image.fromarray((cam * 255).astype(np.uint8)).resize(image.size)
    cam_np = np.array(cam_img, dtype=np.float32) / 255.0
    img_np = np.array(image, dtype=np.float32) / 255.0
    heat = np.stack([cam_np, np.zeros_like(cam_np), np.zeros_like(cam_np)], axis=-1)
    blended = img_np * (1 - 0.5 * cam_np[..., None]) + heat * 0.5 * cam_np[..., None]
    blended = np.clip(blended * 255, 0, 255).astype(np.uint8)
    return Image.fromarray(blended)


def put_metrics(tenant_id, cost_usd, vcpu_seconds):
    cw.put_metric_data(
        Namespace="CGIP",
        MetricData=[
            {
                "MetricName": "CostPerRequest",
                "Dimensions": [{"Name": "tenant_id", "Value": tenant_id}],
                "Value": cost_usd,
                "Unit": "None",
            },
            {
                "MetricName": "VcpuSeconds",
                "Dimensions": [{"Name": "tenant_id", "Value": tenant_id}],
                "Value": vcpu_seconds,
                "Unit": "Seconds",
            },
        ],
    )


def process_message(msg, model, preprocess, cam_gen):
    body = json.loads(msg["Body"])
    job_id = body["job_id"]
    tenant_id = body["tenant_id"]
    s3_key = body["s3_key"]
    print(f"[{job_id}] start tenant={tenant_id} key={s3_key}", flush=True)

    t0 = time.time()

    obj = s3.get_object(Bucket=UPLOADS_BUCKET, Key=s3_key)
    image = Image.open(io.BytesIO(obj["Body"].read())).convert("RGB")

    input_tensor = preprocess(image).unsqueeze(0)
    with torch.no_grad():
        logits = model(input_tensor)
    probs = torch.softmax(logits, dim=1)[0].cpu().numpy()
    pred_class = int(probs.argmax())
    pred_confidence = float(probs[pred_class])

    cam = cam_gen.generate(input_tensor, pred_class)
    overlay = overlay_cam(image, cam)

    pred_key = f"{job_id}/prediction.json"
    cam_key = f"{job_id}/cam.png"

    s3.put_object(
        Bucket=RESULTS_BUCKET,
        Key=pred_key,
        Body=json.dumps({
            "job_id": job_id,
            "predicted_class_index": pred_class,
            "confidence": pred_confidence,
            "top5": [
                {"class_index": int(i), "prob": float(probs[i])}
                for i in probs.argsort()[-5:][::-1]
            ],
        }),
        ContentType="application/json",
    )

    buf = io.BytesIO()
    overlay.save(buf, format="PNG")
    s3.put_object(Bucket=RESULTS_BUCKET, Key=cam_key, Body=buf.getvalue(), ContentType="image/png")

    elapsed = time.time() - t0
    vcpu_seconds = elapsed * TASK_VCPU
    gb_seconds = elapsed * TASK_GB
    estimated_cost = vcpu_seconds * VCPU_PRICE_PER_SEC + gb_seconds * GB_PRICE_PER_SEC

    ddb.update_item(
        Key={"job_id": job_id},
        UpdateExpression=(
            "SET #s = :s, prediction = :p, confidence = :c, "
            "vcpu_seconds = :v, estimated_cost = :e, completed_at = :t, "
            "result_prediction_key = :rk, result_cam_key = :ck"
        ),
        ExpressionAttributeNames={"#s": "status"},
        ExpressionAttributeValues={
            ":s": "COMPLETE",
            ":p": pred_class,
            ":c": Decimal(str(round(pred_confidence, 6))),
            ":v": Decimal(str(round(vcpu_seconds, 4))),
            ":e": Decimal(str(round(estimated_cost, 8))),
            ":t": datetime.now(timezone.utc).isoformat(),
            ":rk": pred_key,
            ":ck": cam_key,
        },
    )

    put_metrics(tenant_id, estimated_cost, vcpu_seconds)

    ddb_quotas.update_item(
        Key={
            "tenant_id": tenant_id,
            "day": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
        },
        UpdateExpression="ADD total_cost :c",
        ExpressionAttributeValues={":c": Decimal(str(round(estimated_cost, 8)))},
    )

    sqs.delete_message(QueueUrl=QUEUE_URL, ReceiptHandle=msg["ReceiptHandle"])

    print(
        f"[{job_id}] done: class={pred_class} conf={pred_confidence:.3f} "
        f"vcpu_s={vcpu_seconds:.2f} cost=${estimated_cost:.6f}",
        flush=True,
    )


def main():
    print("CGIP worker starting...", flush=True)
    model, preprocess = load_model()
    cam_gen = GradCAM(model, model.features[18])
    print("Model loaded.", flush=True)

    while True:
        try:
            resp = sqs.receive_message(
                QueueUrl=QUEUE_URL,
                MaxNumberOfMessages=1,
                WaitTimeSeconds=20,
                VisibilityTimeout=120,
            )
            for msg in resp.get("Messages", []):
                try:
                    process_message(msg, model, preprocess, cam_gen)
                except Exception as e:
                    print(f"[ERROR] msg {msg.get('MessageId')}: {e}", flush=True)
        except KeyboardInterrupt:
            break
        except Exception as e:
            print(f"[ERROR] poll loop: {e}", flush=True)
            time.sleep(5)


if __name__ == "__main__":
    main()
