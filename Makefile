.PHONY: init plan apply fmt

init:
	GOOGLE_OAUTH_ACCESS_TOKEN=$$(gcloud auth print-access-token) terraform init

plan:
	GOOGLE_OAUTH_ACCESS_TOKEN=$$(gcloud auth print-access-token) terraform plan

apply:
	GOOGLE_OAUTH_ACCESS_TOKEN=$$(gcloud auth print-access-token) terraform apply

fmt:
	terraform fmt -recursive
