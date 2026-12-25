terraform {
  backend "s3" {
    bucket       = "cgip-tfstate-sid2026"
    key          = "cgip/dev/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}
