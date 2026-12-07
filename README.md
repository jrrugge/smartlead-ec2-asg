# Smart Lead on AWS: EC2 with Auto Scaling

A Spring Boot app (Smart Lead) running on AWS, built entirely with Terraform. Two servers sit behind a load balancer in two availability zones. If one fails, a new one replaces it by itself.

![Architecture](docs/architecture.png)

## What this builds

- A VPC with public, app and database subnets across two availability zones
- An Application Load Balancer with an ACM certificate, HTTPS only, and a WAF in front
- An Auto Scaling group of EC2 servers (2 minimum, 2 desired, 4 maximum) that pull the app image from ECR
- RDS PostgreSQL, an SQS queue with a dead letter queue, and Secrets Manager for credentials
- Access through SSM Session Manager, with no SSH and no open ports
- GitHub Actions pipelines that plan on every pull request and release new image versions

55 resources in all, created with one `terraform apply`.

## How it is organised

| Folder | What it is |
|---|---|
| `bootstrap/` | The foundation, run once per AWS account: state bucket, image registry, GitHub login role |
| `terraform/` | The platform: network, load balancer, servers, database, queue, secrets |
| `app/` | The Smart Lead application and its Dockerfile |
| `docker-compose.yml` | The file the servers use to start the app |
| `.github/workflows/` | `terraform.yml` (plan on pull request) and `app.yml` (build and release the image) |

The registry lives in `bootstrap/`, not in the platform. A teardown of the platform therefore never deletes your images.

## The full walkthrough

This README is the short version. The step-by-step guide, with every screenshot and the mistakes I made along the way, is the Part 2 article on Medium: **Smart Lead on AWS, EC2 with Auto Scaling** (link to be added).

## What you need

- An AWS account and the AWS CLI, signed in
- Terraform 1.10 or newer
- Docker
- A domain with a Route 53 hosted zone

## Replace these with your own

| Where | Replace |
|---|---|
| `terraform/terraform.tf`, `bootstrap/terraform.tf` | `<ACCOUNT_ID>` with your AWS account number |
| `docker-compose.yml` | `<ACCOUNT_ID>` with your AWS account number |
| `terraform/terraform.tfvars` | `zone_name` and `app_domain` with your own domain |
| `bootstrap/terraform.tfvars` | `github_repo_claim` with your GitHub owner and repository |
| `.github/workflows/*.yml` | `<ACCOUNT_ID>`, only if you use the pipelines |

## Run it

**1. Create the state bucket by hand.** Terraform cannot store its notes in a bucket it has not created yet.

```
aws s3api create-bucket --bucket smartlead-tfstate-<ACCOUNT_ID> --region us-east-1
aws s3api put-bucket-versioning --bucket smartlead-tfstate-<ACCOUNT_ID> \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket smartlead-tfstate-<ACCOUNT_ID> \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

**2. Run bootstrap.** It adopts the bucket and creates the registry and the GitHub role.

```
cd bootstrap
terraform init
ACCT=$(aws sts get-caller-identity --query Account --output text)
terraform import aws_s3_bucket.tfstate smartlead-tfstate-$ACCT
terraform import aws_s3_bucket_versioning.tfstate smartlead-tfstate-$ACCT
terraform import aws_s3_bucket_server_side_encryption_configuration.tfstate smartlead-tfstate-$ACCT
terraform import aws_s3_bucket_public_access_block.tfstate smartlead-tfstate-$ACCT
terraform plan
terraform apply
```

**3. Build and push the image.**

```
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin $ACCT.dkr.ecr.us-east-1.amazonaws.com
cd ../app
TAG=$(git rev-parse --short HEAD)
docker build --platform linux/amd64 -t $ACCT.dkr.ecr.us-east-1.amazonaws.com/smartlead-app:$TAG .
docker push $ACCT.dkr.ecr.us-east-1.amazonaws.com/smartlead-app:$TAG
echo $TAG
```

Put that tag in `app_image_tag` in `terraform/terraform.tfvars`.

**4. Build the platform.** This takes about 10 minutes, plus a couple for the servers to start.

```
cd ../terraform
terraform init
terraform plan
terraform apply
```

**5. Check it.**

```
curl -s https://smartlead.<your-domain>/actuator/health
```

You should see `"status":"UP"`, with the database UP.

![Health check](docs/health-check.png)

## Watch it heal

Terminate one of the two servers and the group replaces it, while the site stays up on the other.

```
aws ec2 terminate-instances --instance-ids <instance-id>
aws autoscaling describe-scaling-activities --auto-scaling-group-name smartlead-asg --max-items 3 --query 'Activities[].[StartTime,Description,StatusCode]' --output table
```

![Self-healing](docs/self-healing.png)

## Tear it down

```
cd terraform
terraform destroy
```

This takes about 6 minutes. The registry, its images and the state bucket stay, because they belong to bootstrap.

![Destroy complete](docs/destroy-complete.png)

## What it costs

About $88 to $95 a month, or about $3 a day, while it is running. The biggest items are the NAT gateway, the load balancer and the database. Destroy the platform when you have finished. These are estimates for us-east-1.

## What a real setup would add

A second NAT gateway and a Multi-AZ database for resilience, which brings the cost to about $135 to $140 a month. Automatic rollback for a bad release. The DNS zone moved into bootstrap.

## Where this goes next

The same app moves to containers on ECS with blue/green deployments, in the next series.
