# RAG Pipeline on AWS

A full-stack Retrieval-Augmented Generation system on AWS with streaming responses, conversation memory, and a React chat interface. The entire infrastructure -- 71 resources across 15 AWS services -- is provisioned, deployed, and torn down with a single command.

## Architecture

```
┌────────────┐        ┌──────────────────┐         ┌────────────────┐
│  Browser   │───────▶│   CloudFront     │────────▶│  S3 (React SPA)│
│  (React)   │        │                  │         └────────────────┘
└─────┬──────┘        │  /api/* ─────────┼──┐
      │               └──────────────────┘  │
      │  sign-in                            │
      │               ┌──────────────────┐  │      ┌────────────────┐
      └──────────────▶│  Cognito         │  └─────▶│  ALB           │
                      │  User Pool       │         └───────┬────────┘
                      └──────────────────┘                 │
                                                           ▼
┌──────────────────────────────────────────────────────────────────────┐
│  VPC (private subnets)                                               │
│                                                                      │
│   ┌──────────────────┐     ┌──────────────┐     ┌────────────────┐   │
│   │  ECS Fargate     │────▶│ RDS Postgres │     │  Lambda:       │   │
│   │  (FastAPI,       │     │ (pgvector)   │◀────│  Ingest        │   │
│   │   streaming SSE) │     └──────────────┘     └───────┬────────┘   │
│   └────────┬─────────┘                                   │           │
│            │              ┌──────────────┐    ┌──────────┴───────┐   │
│            ├─────────────▶│  DynamoDB    │    │  S3 Documents    │   │
│            │  sessions    │  (TTL: 7d)   │    │  (event trigger) │   │
│            │              └──────────────┘    └──────────────────┘   │
│            │              ┌──────────────┐                           │
│            └─────────────▶│  Bedrock     │                           │
│               via NAT GW  │  (Nova Lite) │                           │
│                           └──────────────┘                           │
└──────────────────────────────────────────────────────────────────────┘
```

### Request Flow

1. User authenticates via Cognito (SRP-based, no server-side secrets)
2. React SPA sends query with JWT to CloudFront `/api/*`
3. CloudFront proxies to ALB -> ECS Fargate (FastAPI)
4. Service embeds the query (Bedrock Titan V2, 1024 dimensions)
5. pgvector returns top-5 chunks by cosine similarity (HNSW index)
6. Service streams the LLM response token-by-token as Server-Sent Events
7. Conversation turns are persisted to DynamoDB with 7-day TTL auto-expiration

### Ingestion Flow

1. Upload a document to S3 (or use the [URL ingestion script](INGEST_SCRIPT.md))
2. S3 event notification triggers the ingest Lambda
3. Lambda extracts text (pypdf for PDFs, UTF-8 decode for plaintext/markdown)
4. Text is chunked into 512-word segments with 50-word overlap
5. Each chunk is embedded via Bedrock Titan V2 and inserted into pgvector

## Design Decisions

**pgvector on RDS over OpenSearch Serverless.** Bedrock Knowledge Bases defaults to OpenSearch Serverless with a 2-OCU minimum (~$350/month). A single `db.t4g.micro` PostgreSQL instance with pgvector delivers equivalent vector search for typical document volumes at a fraction of the cost. The tradeoff is custom orchestration code, which provides full control over chunking strategy, similarity thresholds, prompt construction, and re-ranking.

**NAT Gateway over VPC Interface Endpoints.** A single-AZ NAT Gateway provides outbound internet for all VPC resources (Lambda, ECS, Bedrock API). S3 and DynamoDB use free Gateway Endpoints to avoid NAT data processing charges on high-volume paths.

**ECS Fargate with streaming over Lambda.** Lambda's 6 MB response limit and lack of native SSE support make it unsuitable for streaming LLM responses. ECS Fargate runs a FastAPI service behind an ALB, enabling token-by-token streaming via `invoke_model_with_response_stream`. The Lambda-based query endpoint remains available for programmatic/curl access.

**DynamoDB for sessions over RDS.** Conversation history requires fast key-value access patterns (partition by session, sort by turn). DynamoDB's on-demand billing and native TTL auto-expire sessions after 7 days with no cleanup jobs.

## Tech Stack

| Layer | Service | Role |
|---|---|---|
| IaC | Terraform | Provision, update, and destroy all 71 AWS resources |
| CDN / Routing | CloudFront | HTTPS termination, SPA hosting, API routing |
| Frontend | React + TypeScript (Vite) | Chat interface with streaming message rendering |
| Auth | Cognito User Pool | Email-based sign-up/sign-in with JWT tokens |
| Streaming API | ECS Fargate + FastAPI | SSE streaming responses behind ALB |
| Programmatic API | API Gateway (HTTP API) | REST endpoint for non-streaming queries |
| Vector Database | RDS PostgreSQL 16 + pgvector | HNSW-indexed cosine similarity search |
| Embeddings | Bedrock Titan Text Embeddings V2 | 1024-dimension dense vectors |
| LLM | Bedrock Amazon Nova Lite | Grounded answer generation with source citations |
| Sessions | DynamoDB | Conversation history with 7-day TTL |
| Ingestion | Lambda (Python 3.12) | Event-driven document processing pipeline |
| Document Storage | S3 | Source documents with event notifications |
| Networking | VPC, NAT Gateway, Gateway Endpoints | Private compute with controlled outbound access |

## Repository Structure

```
.
├── terraform/                  # Infrastructure (17 files, 71 resources)
│   ├── main.tf                 # Provider, random password, AZ data
│   ├── variables.tf            # Configurable inputs
│   ├── vpc.tf                  # VPC, subnets, NAT GW, IGW, security groups
│   ├── rds.tf                  # PostgreSQL + pgvector
│   ├── s3.tf                   # Document bucket + event notification
│   ├── s3_frontend.tf          # Frontend assets bucket + OAC
│   ├── cloudfront.tf           # Distribution (SPA + API origins)
│   ├── cognito.tf              # User pool + SPA client
│   ├── dynamodb.tf             # Sessions table + gateway endpoint
│   ├── ecs.tf                  # ECR, Fargate service, ALB, target group
│   ├── api_gateway.tf          # HTTP API + CORS
│   ├── lambda_layer.tf         # Shared dependency layer (psycopg2, pypdf)
│   ├── lambda_db_init.tf       # Schema init + one-time invocation
│   ├── lambda_ingest.tf        # Ingest function + S3 trigger
│   ├── lambda_query.tf         # Query function
│   ├── iam.tf                  # Roles + least-privilege policies
│   └── outputs.tf              # URLs, IDs, endpoints
├── lambdas/
│   ├── shared/                 # Modules shared across Lambda functions + ECS
│   │   ├── db.py               # Connection pooling, similarity search, batch insert
│   │   ├── embeddings.py       # Bedrock Titan embedding client
│   │   ├── chunker.py          # Word-boundary chunking with overlap
│   │   ├── sessions.py         # DynamoDB session read/write with TTL
│   │   └── requirements.txt    # Layer dependencies
│   ├── ingest/handler.py       # S3 event -> parse -> chunk -> embed -> store
│   ├── query/handler.py        # Embed -> search -> prompt -> generate -> respond
│   └── db_init/handler.py      # CREATE EXTENSION vector + schema DDL
├── service/                    # ECS streaming query service
│   ├── Dockerfile              # Python 3.12-slim, FastAPI + uvicorn
│   ├── app.py                  # POST /api/query (streaming SSE), GET /api/health
│   ├── auth.py                 # Cognito JWT validation via JWKS
│   └── requirements.txt        # Service dependencies
├── frontend/                   # React SPA
│   ├── src/
│   │   ├── App.tsx             # Auth flow (sign-in/sign-up/confirm/chat)
│   │   ├── auth.ts             # Cognito SRP auth (no Amplify dependency)
│   │   ├── config.ts           # Runtime configuration from build env
│   │   ├── hooks/
│   │   │   └── useStreamingQuery.ts   # SSE stream processing
│   │   └── components/
│   │       ├── Chat.tsx        # Chat container with preconnect
│   │       ├── MessageList.tsx # Streaming message rendering + citations
│   │       └── MessageInput.tsx
│   ├── index.html
│   ├── vite.config.ts
│   └── package.json
└── scripts/
    ├── deploy.sh               # Full deploy: layer + Terraform + Docker + frontend
    ├── teardown.sh             # Full teardown: ECR cleanup + Terraform destroy
    ├── build_layer.sh          # Docker-based Lambda layer compilation
    ├── fetch_urls.py           # Web URL ingestion utility
    ├── requirements.txt        # Script dependencies
    └── urls.txt.example        # Example URL list
```

## Prerequisites

- **AWS CLI** configured with credentials
- **Terraform** >= 1.5
- **Docker** (Lambda layer compilation + ECS container image)
- **Node.js** >= 18 (frontend build)
- **Amazon Bedrock model access** enabled for Titan Text Embeddings V2 and Amazon Nova Lite in your target region

## Deploy

```bash
./scripts/deploy.sh
```

This single command:
1. Builds the Lambda dependency layer inside a Docker container matching the Lambda runtime
2. Copies shared modules into each function directory and the ECS service
3. Provisions all AWS infrastructure via `terraform apply`
4. Builds and pushes the Docker image to ECR
5. Triggers an ECS service redeployment
6. Builds the React frontend with Cognito configuration injected from Terraform outputs
7. Syncs the frontend build to S3 and invalidates the CloudFront cache
8. Outputs the CloudFront URL, API endpoint, and resource identifiers

## Ingest Documents

Upload documents directly to S3 (ingestion is fully event-driven):

```bash
BUCKET=$(cd terraform && terraform output -raw s3_bucket_name)
aws s3 cp document.pdf s3://$BUCKET/
```

Or use the [web URL ingestion script](INGEST_SCRIPT.md) to bulk-load content from web pages and PDFs:

```bash
cd scripts
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python fetch_urls.py urls.txt
```

Supported formats: PDF, plain text, Markdown, HTML. See [INGEST.md](docs/INGEST.md) for pipeline details.

## Query

**Web interface**: Open the CloudFront URL (printed at deploy) in a browser. Create an account, sign in, and start querying.

**API** (programmatic access via API Gateway):

```bash
API_URL=$(cd terraform && terraform output -raw api_endpoint)

curl -X POST "$API_URL" \
  -H "Content-Type: application/json" \
  -d '{"query": "What are the key findings?"}'
```

Response includes the answer, source citations with similarity scores, and a session ID for multi-turn conversations:

```json
{
  "answer": "Based on the documents, the key findings are...",
  "sources": [
    {"source_key": "document.pdf", "score": 0.8742},
    {"source_key": "web/example-com-page-a1b2c3d4.txt", "score": 0.8195}
  ],
  "session_id": "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
}
```

## Teardown

```bash
./scripts/teardown.sh
```

Destroys all AWS resources and cleans up local build artifacts. Every resource is configured for clean deletion:
- S3 buckets: `force_destroy = true`
- ECR: `force_delete = true` (images cleaned before destroy)
- RDS: `skip_final_snapshot = true`, `deletion_protection = false`
- All other resources: stateless, deleted by Terraform dependency graph

## Configuration

Override defaults in `terraform.tfvars` or via CLI flags:

```bash
./scripts/deploy.sh -var="aws_region=us-west-2" -var="db_instance_class=db.t4g.small"
```

| Variable | Default | Description |
|---|---|---|
| `aws_region` | `us-east-1` | AWS deployment region |
| `project_name` | `rag-pipeline` | Resource naming prefix |
| `db_instance_class` | `db.t4g.micro` | RDS instance size |
| `embedding_model_id` | `amazon.titan-embed-text-v2:0` | Bedrock embedding model |
| `llm_model_id` | `us.amazon.nova-lite-v1:0` | Bedrock generation model |

## Networking and Security

- **VPC isolation**: All compute (Lambda, ECS) and data (RDS) resources run in private subnets with no direct internet access
- **NAT Gateway**: Single-AZ NAT provides controlled outbound access for Bedrock API calls and JWKS fetching
- **Gateway Endpoints**: S3 and DynamoDB traffic stays on the AWS backbone (free, avoids NAT data charges)
- **Security groups**: Least-privilege ingress rules -- RDS accepts connections only from Lambda and ECS security groups; ECS accepts traffic only from the ALB
- **IAM**: Scoped policies per service -- ingest Lambda gets S3 read + Bedrock invoke; query Lambda gets Bedrock invoke + DynamoDB; ECS task role gets Bedrock invoke + DynamoDB
- **TLS**: Enforced on PostgreSQL connections (`rds.force_ssl = 1`), CloudFront viewer policy (redirect HTTP to HTTPS), and Cognito JWT validation
- **Authentication**: Cognito User Pool with SRP auth flow -- no client secret stored in the SPA, tokens validated server-side on every request
- **CloudFront OAC**: Frontend S3 bucket is private; access is restricted to the CloudFront distribution via Origin Access Control

## Documentation

- [INGEST.md](docs/INGEST.md) -- Ingestion pipeline architecture and stages
- [INGEST_SCRIPT.md](docs/INGEST_SCRIPT.md) -- Web URL ingestion script setup and usage

## License

MIT
