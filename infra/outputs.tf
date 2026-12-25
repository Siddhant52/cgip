output "vpc_id" {
  value = aws_vpc.main.id
}

output "subnet_ids" {
  value = aws_subnet.public[*].id
}

output "worker_sg_id" {
  value = aws_security_group.worker.id
}
