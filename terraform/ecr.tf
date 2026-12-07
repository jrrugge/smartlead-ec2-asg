data "aws_ecr_repository" "app" {
  name = "${var.project}-app"
}
