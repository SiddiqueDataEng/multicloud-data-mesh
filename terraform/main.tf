# MultiCloud Data Mesh - Main Terraform Configuration
# This file orchestrates the deployment of data mesh infrastructure across AWS, Azure, and GCP

terraform {
  required_version = ">= 1.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
    google = {
      source  = "hashicorp/google"
      version = "~> 4.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.0"
    }
  }

  backend "s3" {
    bucket = "multicloud-data-mesh-terraform-state"
    key    = "data-mesh/terraform.tfstate"
    region = "us-east-1"
    
    # Enable state locking
    dynamodb_table = "terraform-state-lock"
    encrypt        = true
  }
}

# =============================================================================
# Provider Configurations
# =============================================================================

# AWS Provider
provider "aws" {
  region = var.aws_region
  
  default_tags {
    tags = {
      Project     = "MultiCloud Data Mesh"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Owner       = "DataMeshTeam"
    }
  }
}

# Azure Provider
provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
  
  subscription_id = var.azure_subscription_id
  client_id       = var.azure_client_id
  client_secret   = var.azure_client_secret
  tenant_id       = var.azure_tenant_id
}

# Google Cloud Provider
provider "google" {
  project = var.gcp_project_id
  region  = var.gcp_region
  zone    = var.gcp_zone
}

# =============================================================================
# Local Values
# =============================================================================

locals {
  common_tags = {
    Project     = "MultiCloud Data Mesh"
    Environment = var.environment
    ManagedBy   = "Terraform"
    CreatedAt   = timestamp()
  }
  
  # Generate unique resource names
  resource_prefix = "${var.project_name}-${var.environment}"
  
  # Data mesh domains
  domains = [
    "customer",
    "finance", 
    "marketing",
    "operations"
  ]
}

# =============================================================================
# Data Sources
# =============================================================================

# Get current AWS caller identity
data "aws_caller_identity" "current" {}

# Get current Azure client configuration
data "azurerm_client_config" "current" {}

# Get current GCP project
data "google_project" "current" {}

# =============================================================================
# AWS Infrastructure Module
# =============================================================================

module "aws_infrastructure" {
  source = "./aws"
  
  # Basic configuration
  region              = var.aws_region
  environment         = var.environment
  resource_prefix     = local.resource_prefix
  
  # Data Lake configuration
  data_lake_bucket    = "${local.resource_prefix}-data-lake-aws"
  enable_versioning   = true
  enable_encryption   = true
  
  # Compute configuration
  redshift_cluster_identifier = "${local.resource_prefix}-redshift"
  redshift_node_type         = var.aws_redshift_node_type
  redshift_number_of_nodes   = var.aws_redshift_number_of_nodes
  
  # EMR configuration
  emr_cluster_name    = "${local.resource_prefix}-emr"
  emr_release_label   = var.aws_emr_release_label
  emr_instance_type   = var.aws_emr_instance_type
  
  # Networking
  vpc_cidr            = var.aws_vpc_cidr
  availability_zones  = var.aws_availability_zones
  
  # Tags
  tags = local.common_tags
}

# =============================================================================
# Azure Infrastructure Module
# =============================================================================

module "azure_infrastructure" {
  source = "./azure"
  
  # Basic configuration
  location            = var.azure_location
  environment         = var.environment
  resource_prefix     = local.resource_prefix
  
  # Resource Group
  resource_group_name = "${local.resource_prefix}-rg"
  
  # Data Lake configuration
  storage_account_name     = replace("${local.resource_prefix}storage", "-", "")
  data_lake_name          = "${local.resource_prefix}-adls"
  enable_hierarchical_namespace = true
  
  # Synapse configuration
  synapse_workspace_name   = "${local.resource_prefix}-synapse"
  synapse_sql_pool_name   = "${local.resource_prefix}_sql_pool"
  synapse_spark_pool_name = "${local.resource_prefix}_spark_pool"
  
  # Data Factory configuration
  data_factory_name       = "${local.resource_prefix}-adf"
  
  # Event Hub configuration
  event_hub_namespace     = "${local.resource_prefix}-eventhub"
  
  # Tags
  tags = local.common_tags
}

# =============================================================================
# GCP Infrastructure Module
# =============================================================================

module "gcp_infrastructure" {
  source = "./gcp"
  
  # Basic configuration
  project_id          = var.gcp_project_id
  region              = var.gcp_region
  zone                = var.gcp_zone
  environment         = var.environment
  resource_prefix     = local.resource_prefix
  
  # BigQuery configuration
  dataset_id          = replace("${local.resource_prefix}_dataset", "-", "_")
  dataset_location    = var.gcp_region
  
  # Cloud Storage configuration
  data_lake_bucket    = "${local.resource_prefix}-data-lake-gcp"
  bucket_location     = var.gcp_region
  
  # Dataflow configuration
  dataflow_region     = var.gcp_region
  dataflow_zone       = var.gcp_zone
  
  # Pub/Sub configuration
  pubsub_topic        = "${local.resource_prefix}-topic"
  
  # Labels
  labels = {
    project     = replace(lower(var.project_name), " ", "-")
    environment = var.environment
    managed_by  = "terraform"
  }
}

# =============================================================================
# Kubernetes Clusters
# =============================================================================

# AWS EKS Cluster
module "aws_eks" {
  source = "./aws/eks"
  
  cluster_name        = "${local.resource_prefix}-eks"
  cluster_version     = var.kubernetes_version
  vpc_id              = module.aws_infrastructure.vpc_id
  subnet_ids          = module.aws_infrastructure.private_subnet_ids
  
  # Node groups
  node_groups = {
    data_mesh_nodes = {
      instance_types = ["m5.xlarge"]
      min_size      = 2
      max_size      = 10
      desired_size  = 3
    }
  }
  
  tags = local.common_tags
}

# Azure AKS Cluster
module "azure_aks" {
  source = "./azure/aks"
  
  cluster_name        = "${local.resource_prefix}-aks"
  resource_group_name = module.azure_infrastructure.resource_group_name
  location            = var.azure_location
  kubernetes_version  = var.kubernetes_version
  
  # Node pool
  default_node_pool = {
    name       = "datamesh"
    vm_size    = "Standard_D4s_v3"
    node_count = 3
    min_count  = 2
    max_count  = 10
  }
  
  tags = local.common_tags
}

# GCP GKE Cluster
module "gcp_gke" {
  source = "./gcp/gke"
  
  cluster_name       = "${local.resource_prefix}-gke"
  location           = var.gcp_zone
  kubernetes_version = var.kubernetes_version
  
  # Node pool
  node_pools = [{
    name         = "data-mesh-pool"
    machine_type = "e2-standard-4"
    min_count    = 2
    max_count    = 10
    initial_count = 3
  }]
  
  labels = {
    project     = replace(lower(var.project_name), " ", "-")
    environment = var.environment
  }
}

# =============================================================================
# Data Mesh Platform Deployment
# =============================================================================

# Deploy Airflow on each Kubernetes cluster
module "airflow_aws" {
  source = "./kubernetes/airflow"
  
  cluster_endpoint = module.aws_eks.cluster_endpoint
  cluster_ca_certificate = module.aws_eks.cluster_ca_certificate
  cluster_token = module.aws_eks.cluster_token
  
  namespace = "airflow"
  cloud_provider = "aws"
  
  # Airflow configuration
  airflow_config = {
    executor = "KubernetesExecutor"
    fernet_key = var.airflow_fernet_key
    secret_key = var.airflow_secret_key
  }
  
  # AWS-specific configuration
  aws_config = {
    region = var.aws_region
    s3_bucket = module.aws_infrastructure.data_lake_bucket
  }
}

module "airflow_azure" {
  source = "./kubernetes/airflow"
  
  cluster_endpoint = module.azure_aks.cluster_endpoint
  cluster_ca_certificate = module.azure_aks.cluster_ca_certificate
  cluster_token = module.azure_aks.cluster_token
  
  namespace = "airflow"
  cloud_provider = "azure"
  
  # Airflow configuration
  airflow_config = {
    executor = "KubernetesExecutor"
    fernet_key = var.airflow_fernet_key
    secret_key = var.airflow_secret_key
  }
  
  # Azure-specific configuration
  azure_config = {
    resource_group = module.azure_infrastructure.resource_group_name
    storage_account = module.azure_infrastructure.storage_account_name
  }
}

module "airflow_gcp" {
  source = "./kubernetes/airflow"
  
  cluster_endpoint = module.gcp_gke.cluster_endpoint
  cluster_ca_certificate = module.gcp_gke.cluster_ca_certificate
  cluster_token = module.gcp_gke.cluster_token
  
  namespace = "airflow"
  cloud_provider = "gcp"
  
  # Airflow configuration
  airflow_config = {
    executor = "KubernetesExecutor"
    fernet_key = var.airflow_fernet_key
    secret_key = var.airflow_secret_key
  }
  
  # GCP-specific configuration
  gcp_config = {
    project_id = var.gcp_project_id
    region = var.gcp_region
  }
}

# =============================================================================
# Data Catalog and Governance
# =============================================================================

# Deploy Starburst/Trino for federated queries
module "starburst" {
  source = "./kubernetes/starburst"
  
  # Deploy on AWS EKS as the primary cluster
  cluster_endpoint = module.aws_eks.cluster_endpoint
  cluster_ca_certificate = module.aws_eks.cluster_ca_certificate
  cluster_token = module.aws_eks.cluster_token
  
  namespace = "starburst"
  
  # Multi-cloud catalog configuration
  catalogs = {
    aws_redshift = {
      connector = "redshift"
      connection_url = module.aws_infrastructure.redshift_endpoint
    }
    azure_synapse = {
      connector = "sqlserver"
      connection_url = module.azure_infrastructure.synapse_endpoint
    }
    gcp_bigquery = {
      connector = "bigquery"
      project_id = var.gcp_project_id
    }
  }
}

# Deploy Apache Atlas for metadata management
module "atlas" {
  source = "./kubernetes/atlas"
  
  # Deploy on AWS EKS
  cluster_endpoint = module.aws_eks.cluster_endpoint
  cluster_ca_certificate = module.aws_eks.cluster_ca_certificate
  cluster_token = module.aws_eks.cluster_token
  
  namespace = "atlas"
  
  # Multi-cloud metadata sources
  metadata_sources = {
    aws = {
      s3_buckets = [module.aws_infrastructure.data_lake_bucket]
      glue_databases = [module.aws_infrastructure.glue_database]
    }
    azure = {
      storage_accounts = [module.azure_infrastructure.storage_account_name]
      synapse_workspaces = [module.azure_infrastructure.synapse_workspace_name]
    }
    gcp = {
      bigquery_datasets = [module.gcp_infrastructure.dataset_id]
      storage_buckets = [module.gcp_infrastructure.data_lake_bucket]
    }
  }
}

# =============================================================================
# Monitoring and Observability
# =============================================================================

module "monitoring" {
  source = "./kubernetes/monitoring"
  
  # Deploy on all clusters
  clusters = {
    aws = {
      endpoint = module.aws_eks.cluster_endpoint
      ca_certificate = module.aws_eks.cluster_ca_certificate
      token = module.aws_eks.cluster_token
    }
    azure = {
      endpoint = module.azure_aks.cluster_endpoint
      ca_certificate = module.azure_aks.cluster_ca_certificate
      token = module.azure_aks.cluster_token
    }
    gcp = {
      endpoint = module.gcp_gke.cluster_endpoint
      ca_certificate = module.gcp_gke.cluster_ca_certificate
      token = module.gcp_gke.cluster_token
    }
  }
  
  # Monitoring configuration
  prometheus_config = {
    retention = "30d"
    storage_size = "100Gi"
  }
  
  grafana_config = {
    admin_password = var.grafana_admin_password
  }
  
  jaeger_config = {
    storage_type = "elasticsearch"
  }
}

# =============================================================================
# Outputs
# =============================================================================

output "aws_infrastructure" {
  description = "AWS infrastructure outputs"
  value = {
    vpc_id = module.aws_infrastructure.vpc_id
    data_lake_bucket = module.aws_infrastructure.data_lake_bucket
    redshift_endpoint = module.aws_infrastructure.redshift_endpoint
    eks_cluster_name = module.aws_eks.cluster_name
  }
}

output "azure_infrastructure" {
  description = "Azure infrastructure outputs"
  value = {
    resource_group_name = module.azure_infrastructure.resource_group_name
    storage_account_name = module.azure_infrastructure.storage_account_name
    synapse_endpoint = module.azure_infrastructure.synapse_endpoint
    aks_cluster_name = module.azure_aks.cluster_name
  }
}

output "gcp_infrastructure" {
  description = "GCP infrastructure outputs"
  value = {
    project_id = var.gcp_project_id
    dataset_id = module.gcp_infrastructure.dataset_id
    data_lake_bucket = module.gcp_infrastructure.data_lake_bucket
    gke_cluster_name = module.gcp_gke.cluster_name
  }
}

output "data_mesh_endpoints" {
  description = "Data mesh platform endpoints"
  value = {
    starburst_coordinator = module.starburst.coordinator_endpoint
    atlas_ui = module.atlas.ui_endpoint
    grafana_dashboard = module.monitoring.grafana_endpoint
  }
  sensitive = true
}