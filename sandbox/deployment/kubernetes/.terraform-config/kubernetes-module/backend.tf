terraform {
  backend "s3" {
    key          = "dev/kubernetes.tfstate"
    region       = "ap-northeast-2"
    encrypt      = true
    use_lockfile = true
  }
}
