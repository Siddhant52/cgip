variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "project" {
  type    = string
  default = "cgip"
}

variable "env" {
  type    = string
  default = "dev"
}

variable "suffix" {
  type    = string
  default = "sid2026"
}

variable "alarm_email" {
  type = string
}

variable "quota_limit" {
  type    = number
  default = 5
}
