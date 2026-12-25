import http from 'k6/http';
import { check } from 'k6';

const API_URL = __ENV.API_URL;
const TOKEN = __ENV.TOKEN;
const S3_KEY = __ENV.S3_KEY || 'api-test-1/input.jpg';

export const options = {
  scenarios: {
    ramp: {
      executor: 'ramping-arrival-rate',
      startRate: 0,
      timeUnit: '1s',
      preAllocatedVUs: 20,
      maxVUs: 50,
      stages: [
        { target: 1, duration: '10s' },
        { target: 1, duration: '60s' },
        { target: 2, duration: '10s' },
        { target: 2, duration: '60s' },
        { target: 0, duration: '10s' },
      ],
    },
  },
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<1500'],
  },
};

export default function () {
  const res = http.post(`${API_URL}/jobs`, JSON.stringify({ s3_key: S3_KEY }), {
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${TOKEN}`,
    },
  });
  check(res, { 'status is 202': (r) => r.status === 202 });
}
