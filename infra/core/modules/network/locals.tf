locals {
  namespace = var.namespace

  vpc = {
    name = "main"

    cidr_block           = "10.0.0.0/16"
    enable_dns_support   = true
    enable_dns_hostnames = true
  }

  natgw = {
    name = "main"
  }

  # EKS Auto Mode가 로드밸런서를 배치할 서브넷을 찾는 태그다. 인터넷용은 공용, 내부용은 사설 서브넷에 붙인다
  public_subnet = [{
    name = "public-a"

    cidr_block              = "10.0.1.0/24"
    availability_zone       = "ap-northeast-2a"
    map_public_ip_on_launch = true

    tags = {
      "kubernetes.io/role/elb" = "1"
    }
    }, {
    name = "public-b"

    cidr_block              = "10.0.2.0/24"
    availability_zone       = "ap-northeast-2b"
    map_public_ip_on_launch = true

    tags = {
      "kubernetes.io/role/elb" = "1"
    }
  }]

  private_subnet = [{
    name = "private-a"

    cidr_block              = "10.0.101.0/24"
    availability_zone       = "ap-northeast-2a"
    map_public_ip_on_launch = false

    tags = {
      "kubernetes.io/role/internal-elb" = "1"
    }
    }, {
    name = "private-b"

    cidr_block              = "10.0.102.0/24"
    availability_zone       = "ap-northeast-2b"
    map_public_ip_on_launch = false

    tags = {
      "kubernetes.io/role/internal-elb" = "1"
    }
  }]

}
