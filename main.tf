terraform {
  required_providers {
    vkcs = {
      source  = "vk-cs/vkcs"
      version = ">= 0.7.0"
    }
  }
}

provider "vkcs" {
  username   = var.vkcs_username
  password   = var.vkcs_password
  project_id = var.vkcs_project_id
  region     = "RegionOne"
}

variable "vkcs_username" { type = string }
variable "vkcs_password" {
  type      = string
  sensitive = true
}
variable "vkcs_project_id" { type = string }

variable "lastname" {
  type    = string
  default = "ivanov"
}

variable "az_list" {
  type    = list(string)
  default = ["MS1", "PA2", "ME1"]
}

data "vkcs_images_image" "ubuntu" {
  visibility = "public"
  default    = true
  properties = {
    mcs_os_distro  = "ubuntu"
    mcs_os_version = "22.04"
  }
}

data "vkcs_compute_flavor" "basic" {
  vcpus = 1
  ram   = 2048
}

data "vkcs_networking_network" "ext_net" {
  name = "ext-net"
}

resource "vkcs_networking_network" "redis_net" {
  name = "redis-sentinel-net"
}

resource "vkcs_networking_subnet" "redis_subnet" {
  name       = "redis-sentinel-subnet"
  network_id = vkcs_networking_network.redis_net.id
  cidr       = "192.168.20.0/24"
}

resource "vkcs_networking_router" "redis_router" {
  name                = "redis-router"
  external_network_id = data.vkcs_networking_network.ext_net.id
}

resource "vkcs_networking_router_interface" "redis_router_iface" {
  router_id = vkcs_networking_router.redis_router.id
  subnet_id = vkcs_networking_subnet.redis_subnet.id
}

resource "vkcs_networking_secgroup" "redis_sg" {
  name        = "redis-sentinel-sg"
  description = "Ports for SSH, Redis (6379) and Sentinel (26379)"
}

resource "vkcs_networking_secgroup_rule" "allow_all_internal" {
  direction         = "ingress"
  protocol          = "tcp"
  port_range_min    = 1
  port_range_max    = 65535
  remote_ip_prefix  = "192.168.20.0/24"
  security_group_id = vkcs_networking_secgroup.redis_sg.id
}

resource "vkcs_networking_secgroup_rule" "ssh" {
  direction         = "ingress"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = vkcs_networking_secgroup.redis_sg.id
}

# 3 виртуальные машины Ubuntu 22.04, 10GB ceph-ssd в зонах MS1, PA2, ME1
resource "vkcs_compute_instance" "redis_nodes" {
  count             = 3
  name              = "Ubuntu-${count.index + 1}-${var.lastname}"
  flavor_id         = data.vkcs_compute_flavor.basic.id
  availability_zone = var.az_list[count.index]
  security_group_ids = [
    vkcs_networking_secgroup.redis_sg.id
  ]

  block_device {
    uuid                  = data.vkcs_images_image.ubuntu.id
    source_type           = "image"
    destination_type      = "volume"
    volume_type           = "ceph-ssd"
    volume_size           = 10
    boot_index            = 0
    delete_on_termination = true
  }

  network {
    uuid = vkcs_networking_network.redis_net.id
  }

  depends_on = [vkcs_networking_router_interface.redis_router_iface]
}
