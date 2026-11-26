# 9. Migrate Core Spry Services to Google Cloud Platform

Date: 2026-11-26
Status: Accepted

## Context

In Labs 4–7, Spry was deployed to AWS using Terraform (`infra/`). We now evaluate moving Spry's core application stack (frontend, FastAPI backend, and PostgreSQL database) to Google Cloud Platform (`gcp/`), while keeping secondary features (Cognito authentication, weekly email reports, and AI agenda parsing) either on AWS or deferred.

## Service Mapping & Decisions

| Spry on AWS | On Google Cloud | What is different | Decision |
|---|---|---|---|
| S3 + CloudFront (Free plan) + WAF, static frontend | Firebase Hosting | CDN + managed TLS included; free plan 10 GB stored, 360 MB/day egress | **Replace** with Firebase Hosting (with `/api/**` rewrite to Cloud Run) |
| Lambda + Function URL, FastAPI | Cloud Run | Runs standard HTTP container, scales to zero, HTTPS URL included, no 15-min limit or Lambda adapter | **Replace** with Cloud Run |
| ECR | Artifact Registry | 0.5 GB free tier | **Replace** with Artifact Registry |
| Aurora Serverless v2 (0–1 ACU, pauses) | Cloud SQL for PostgreSQL (`db-f1-micro`) | Does not pause on idle; bills continuously until stopped | **Replace** with Cloud SQL (`db-f1-micro`) stopped when idle |
| DynamoDB (if moving off SQL) | Firestore | Serverless NoSQL with 50k reads/20k writes daily free; requires rewriting SQL/joins | **Drop** (keep relational PostgreSQL) |
| Cognito user pool + Google | Identity Platform (Firebase Auth) | 50,000 MAU free vs Cognito's 10,000 | **Keep on AWS** for now (stretch goal) |
| EventBridge Scheduler | Cloud Scheduler | 3 jobs free per billing account, then $0.10/job/month | **Keep on AWS** for now |
| SQS | Pub/Sub (or Cloud Tasks) | Push to Cloud Run or work queue | **Keep on AWS** for now |
| S3 event -> Lambda | Cloud Storage + Eventarc -> Cloud Run | Event-driven container invocation | **Keep on AWS** for now |
| SES | No native GCP service | Requires third-party provider (SendGrid/Mailgun) or keeping SES | **Keep SES on AWS** (or SendGrid if full exit) |
| Bedrock (Claude, Nova) | Vertex AI (Gemini / Model Garden) | Trial credits do not cover partner models like Claude | **Keep on AWS** (Bedrock) |
| SSM Parameter Store / Secrets Manager | Secret Manager | 6 active secret versions free | **Replace** for GCP DB password |
| CloudWatch Logs | Cloud Logging | Native Cloud Run / Cloud SQL logging | **Replace** (automatic for GCP services) |
| IAM roles | Service accounts + IAM roles | Workload Identity Federation for CI | **Replace** with least-privilege GCP service accounts |
| Terraform `aws` provider | Terraform `google` provider | Same HCL workflow, separate state in `gcp/` | **Add** `gcp/` alongside `infra/` |

## Key Architectural Answers

### 1. The Database Choice
- **Cloud SQL around the clock (`db-f1-micro`):** Keeps the existing SQLAlchemy + Alembic + PostgreSQL codebase intact with zero rewrite and low same-region latency to Cloud Run (`us-central1`). However, it does not auto-pause and costs ~$9.37/month ($7.67 compute + $1.70 for 10 GB SSD).
- **Cloud SQL stopped at night/between demos:** Drops compute cost to ~$0.21–$1.76/month while keeping 10 GB SSD storage at $1.70/month (~$1.91–$3.46/month total). Requires a manual or Cloud Scheduler start/stop workflow and adds ~1–2 minutes of cold-start time when waking.
- **Firestore:** Reduces idle and student-traffic cost to $0/month (50,000 free reads/day), but is NoSQL—all relational tables, foreign keys, joins, and Alembic migrations would have to be rewritten, and list endpoints would need careful read budgeting.
- **Keep database on AWS (cross-cloud):** Avoids migrating data, but adds 80–150 ms cross-cloud network latency per SQL query, incurs AWS data egress fees, and exposes Aurora publicly or requires a VPN/tunnel.
- **Decision:** Use **Cloud SQL for PostgreSQL (`db-f1-micro`)** in `us-central1`, stopped when not in use. This preserves 100% of our SQLAlchemy/Alembic code without cross-cloud latency.

### 2. E-mail Provider and Secret Storage
Google Cloud has no native transactional e-mail service comparable to AWS SES. We keep **AWS SES** for the weekly report (multicloud) or use **SendGrid** if consolidating off AWS. Its API key or SMTP credentials live in **GCP Secret Manager** (within the 6 free active secret versions) and are injected into Cloud Run as an environment variable via `secret_key_ref`—never committed to Git or Terraform `.tfvars`.

### 3. Features Not Moved (and Why)
We do **not** move:
1. **Authentication (Cognito):** Already configured with Google Federation in `infra/auth.tf`; moving to Identity Platform requires re-registering OAuth redirect URIs and updating frontend/backend JWT verification.
2. **Weekly Reports (EventBridge + SQS + SES):** Tightly coupled to AWS SES; keeping it on AWS avoids introducing a third-party e-mail vendor.
3. **AI Agenda Parser (Bedrock):** GCP Free Trial credits do not cover partner models like Claude on Vertex AI, whereas Bedrock works out of the box with existing IAM permissions.

## Consequences
- `gcp/` has its own isolated Terraform state so a GCP plan cannot accidentally destroy AWS resources.
- The backend Docker image (`backend/Dockerfile`) runs standard `uvicorn` listening on `$PORT` without Mangum or Lambda Web Adapter, making it portable between local Docker, Cloud Run, and any container host.
