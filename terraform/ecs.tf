# -----------------------------------------------------------------------------
# ECR Repository
# -----------------------------------------------------------------------------
resource "aws_ecr_repository" "query_service" {
  name         = "${var.project_name}-query-service"
  force_delete = true

  image_scanning_configuration {
    scan_on_push = false
  }

  tags = { Name = "${var.project_name}-query-service" }
}

# -----------------------------------------------------------------------------
# ECS Cluster
# -----------------------------------------------------------------------------
resource "aws_ecs_cluster" "main" {
  name = "${var.project_name}-cluster"

  tags = { Name = "${var.project_name}-cluster" }
}

# -----------------------------------------------------------------------------
# CloudWatch Log Group for ECS
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "ecs" {
  name              = "/ecs/${var.project_name}-query-service"
  retention_in_days = 3

  tags = { Name = "${var.project_name}-ecs-logs" }
}

# -----------------------------------------------------------------------------
# ECS Task Definition
# -----------------------------------------------------------------------------
resource "aws_ecs_task_definition" "query_service" {
  family                   = "${var.project_name}-query-service"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([
    {
      name      = "query-service"
      image     = "${aws_ecr_repository.query_service.repository_url}:latest"
      essential = true

      portMappings = [
        {
          containerPort = 8000
          protocol      = "tcp"
        }
      ]

      environment = [
        { name = "DB_HOST", value = aws_db_instance.postgres.address },
        { name = "DB_PORT", value = tostring(aws_db_instance.postgres.port) },
        { name = "DB_NAME", value = var.db_name },
        { name = "DB_USER", value = var.db_username },
        { name = "DB_PASSWORD", value = random_password.db_password.result },
        { name = "EMBEDDING_MODEL_ID", value = var.embedding_model_id },
        { name = "LLM_MODEL_ID", value = var.llm_model_id },
        { name = "SESSIONS_TABLE_NAME", value = aws_dynamodb_table.sessions.name },
        { name = "SESSION_TTL_DAYS", value = "7" },
        { name = "COGNITO_USER_POOL_ID", value = aws_cognito_user_pool.main.id },
        { name = "COGNITO_REGION", value = var.aws_region },
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "ecs"
        }
      }

      healthCheck = {
        command     = ["CMD-SHELL", "curl -f http://localhost:8000/api/health || exit 1"]
        interval    = 30
        timeout     = 5
        retries     = 3
        startPeriod = 10
      }
    }
  ])

  tags = { Name = "${var.project_name}-query-service" }
}

# -----------------------------------------------------------------------------
# Application Load Balancer (CloudFront -> ALB -> ECS)
# -----------------------------------------------------------------------------
resource "aws_lb" "ecs" {
  name               = "${var.project_name}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = [aws_subnet.public_a.id, aws_subnet.public_b.id]

  tags = { Name = "${var.project_name}-alb" }
}

resource "aws_lb_target_group" "ecs" {
  name        = "${var.project_name}-ecs-tg"
  port        = 8000
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  target_type = "ip"

  health_check {
    path                = "/api/health"
    port                = "traffic-port"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }

  tags = { Name = "${var.project_name}-ecs-tg" }
}

resource "aws_lb_listener" "ecs" {
  load_balancer_arn = aws_lb.ecs.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.ecs.arn
  }
}

# -----------------------------------------------------------------------------
# ECS Service
# NOTE: ECS Express Mode may use a different resource type. If the Terraform
# AWS provider does not yet support Express Mode, this uses standard Fargate.
# Update to Express Mode resources when available.
# -----------------------------------------------------------------------------
resource "aws_ecs_service" "query_service" {
  name            = "${var.project_name}-query-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.query_service.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets         = [aws_subnet.private_a.id]
    security_groups = [aws_security_group.ecs.id]
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.ecs.arn
    container_name   = "query-service"
    container_port   = 8000
  }

  # Allow Terraform to deploy even if image doesn't exist yet on first apply
  lifecycle {
    ignore_changes = [task_definition]
  }

  tags = { Name = "${var.project_name}-query-service" }
}
