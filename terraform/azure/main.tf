# =============================================================
# FinTech Cloud Migration — Azure Infrastructure
# Terraform: AKS, ADF, Synapse, Storage, Networking
# =============================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.80"
    }
  }

  backend "azurerm" {
    resource_group_name  = "fintech-terraform-rg"
    storage_account_name = "fintechterraformstate"
    container_name       = "tfstate"
    key                  = "azure/terraform.tfstate"
  }
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy = false
    }
  }
}

# ─────────────────────────────────────────
# Resource Group
# ─────────────────────────────────────────
resource "azurerm_resource_group" "fintech_rg" {
  name     = "${var.project_name}-${var.environment}-rg"
  location = var.azure_region

  tags = {
    Project     = "fintech-cloud-migration"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

# ─────────────────────────────────────────
# Virtual Network
# ─────────────────────────────────────────
resource "azurerm_virtual_network" "fintech_vnet" {
  name                = "${var.project_name}-vnet"
  location            = azurerm_resource_group.fintech_rg.location
  resource_group_name = azurerm_resource_group.fintech_rg.name
  address_space       = [var.vnet_cidr]
}

resource "azurerm_subnet" "aks_subnet" {
  name                 = "aks-subnet"
  resource_group_name  = azurerm_resource_group.fintech_rg.name
  virtual_network_name = azurerm_virtual_network.fintech_vnet.name
  address_prefixes     = [var.aks_subnet_cidr]
}

# ─────────────────────────────────────────
# AKS — Managed Kubernetes
# ─────────────────────────────────────────
resource "azurerm_kubernetes_cluster" "fintech_aks" {
  name                = "${var.project_name}-aks"
  location            = azurerm_resource_group.fintech_rg.location
  resource_group_name = azurerm_resource_group.fintech_rg.name
  dns_prefix          = "${var.project_name}-aks"
  kubernetes_version  = var.k8s_version

  default_node_pool {
    name                = "system"
    node_count          = 2
    vm_size             = "Standard_D4s_v3"
    vnet_subnet_id      = azurerm_subnet.aks_subnet.id
    enable_auto_scaling = true
    min_count           = 2
    max_count           = 5
    os_disk_size_gb     = 100
  }

  identity {
    type = "SystemAssigned"
  }

  network_profile {
    network_plugin     = "azure"
    network_policy     = "calico"
    load_balancer_sku  = "standard"
    outbound_type      = "loadBalancer"
  }

  oms_agent {
    log_analytics_workspace_id = azurerm_log_analytics_workspace.fintech_law.id
  }

  azure_active_directory_role_based_access_control {
    managed            = true
    azure_rbac_enabled = true
  }

  tags = {
    Environment = var.environment
    Project     = var.project_name
  }
}

# AKS additional node pool for fintech workloads
resource "azurerm_kubernetes_cluster_node_pool" "fintech_workload" {
  name                  = "fintech"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.fintech_aks.id
  vm_size               = "Standard_D8s_v3"
  node_count            = 2
  enable_auto_scaling   = true
  min_count             = 2
  max_count             = 8
  vnet_subnet_id        = azurerm_subnet.aks_subnet.id

  node_taints = ["workload=fintech:NoSchedule"]
  node_labels = { role = "fintech-workload" }
}

# ─────────────────────────────────────────
# Azure Data Factory
# ─────────────────────────────────────────
resource "azurerm_data_factory" "fintech_adf" {
  name                = "${var.project_name}-adf-${var.environment}"
  location            = azurerm_resource_group.fintech_rg.location
  resource_group_name = azurerm_resource_group.fintech_rg.name

  identity {
    type = "SystemAssigned"
  }
}

# ─────────────────────────────────────────
# Azure Synapse Analytics
# ─────────────────────────────────────────
resource "azurerm_storage_account" "synapse_storage" {
  name                     = "${var.project_name}synapse${var.environment}"
  resource_group_name      = azurerm_resource_group.fintech_rg.name
  location                 = azurerm_resource_group.fintech_rg.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  account_kind             = "StorageV2"
  is_hns_enabled           = true  # ADLS Gen2
}

resource "azurerm_synapse_workspace" "fintech_synapse" {
  name                                 = "${var.project_name}-synapse-${var.environment}"
  resource_group_name                  = azurerm_resource_group.fintech_rg.name
  location                             = azurerm_resource_group.fintech_rg.location
  storage_data_lake_gen2_filesystem_id = azurerm_storage_data_lake_gen2_filesystem.synapse_fs.id
  sql_administrator_login              = var.synapse_admin_user
  sql_administrator_login_password     = var.synapse_admin_password

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_storage_data_lake_gen2_filesystem" "synapse_fs" {
  name               = "synapse"
  storage_account_id = azurerm_storage_account.synapse_storage.id
}

# ─────────────────────────────────────────
# Log Analytics Workspace
# ─────────────────────────────────────────
resource "azurerm_log_analytics_workspace" "fintech_law" {
  name                = "${var.project_name}-law-${var.environment}"
  location            = azurerm_resource_group.fintech_rg.location
  resource_group_name = azurerm_resource_group.fintech_rg.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

# ─────────────────────────────────────────
# Outputs
# ─────────────────────────────────────────
output "aks_cluster_name" {
  value = azurerm_kubernetes_cluster.fintech_aks.name
}

output "aks_kube_config" {
  value     = azurerm_kubernetes_cluster.fintech_aks.kube_config_raw
  sensitive = true
}

output "adf_name" {
  value = azurerm_data_factory.fintech_adf.name
}

output "synapse_workspace_name" {
  value = azurerm_synapse_workspace.fintech_synapse.name
}
