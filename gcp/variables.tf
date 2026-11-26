variable "project_id" {
  description = "Google Cloud project ID"
  type        = string
  default     = "spry-khrystyna-2026"
}

variable "region" {
  description = "Google Cloud region for all resources"
  type        = string
  default     = "us-central1"
}

variable "db_tier" {
  description = "Cloud SQL machine tier"
  type        = string
  default     = "db-f1-micro"
}

variable "backend_image" {
  description = "Container image URI in Artifact Registry"
  type        = string
  default     = "us-central1-docker.pkg.dev/spry-khrystyna-2026/spry-backend/api:latest"
}
