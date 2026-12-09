# The database password is generated fresh each time Terraform runs and is never
# saved in the plan or the state. Increase this number to rotate it (the database
# and the secret both read it, so they always change together).
locals {
  db_password_version = 1
}

ephemeral "random_password" "db" {
  length  = 24
  special = false
}

resource "aws_secretsmanager_secret" "db" {
  name                    = "smartlead/db"
  recovery_window_in_days = 0 # lab: delete immediately so the name can be reused
}

# The six keys the app reads as Spring properties, assembled from real resources
resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id

  secret_string_wo = jsonencode({
    "spring.datasource.url"      = "jdbc:postgresql://${aws_db_instance.main.address}:5432/${aws_db_instance.main.db_name}?sslmode=require"
    "spring.datasource.username" = aws_db_instance.main.username
    "spring.datasource.password" = ephemeral.random_password.db.result
    "aws.queque-url"             = aws_sqs_queue.analysis.url
    "app.queue.name"             = aws_sqs_queue.analysis.name
    "enable.fake.hf"             = "true"
  })
  secret_string_wo_version = local.db_password_version
}