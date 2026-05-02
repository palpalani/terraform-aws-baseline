SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

# Override on the CLI: `make plan VAR_FILE=prod.tfvars`
VAR_FILE       ?= terraform.tfvars
PLAN_FILE      ?= tfplan
BACKEND_CONFIG ?= backend.hcl

# Tools — terraform by default; export TF=tofu to run on OpenTofu.
TF ?= terraform

.PHONY: help init plan apply destroy fmt validate tfsec tflint state-list state-mv import-example lockfile-multiplatform

## help: Print this help (one line per `## ` comment)
help:
	@grep -E '^## ' Makefile | sed -E 's/^## //'

## init: terraform init with backend config from $(BACKEND_CONFIG)
init:
	$(TF) init -backend-config=$(BACKEND_CONFIG)

## plan: terraform plan, saving to $(PLAN_FILE)
plan:
	$(TF) plan -var-file=$(VAR_FILE) -out=$(PLAN_FILE)

## apply: terraform apply of the saved $(PLAN_FILE)
apply:
	$(TF) apply $(PLAN_FILE)

## destroy: terraform apply -destroy (safer than `terraform destroy`)
destroy:
	$(TF) apply -destroy -var-file=$(VAR_FILE)

## fmt: terraform fmt -recursive on the whole repo
fmt:
	$(TF) fmt -recursive

## validate: terraform validate (no AWS calls)
validate:
	$(TF) validate

## tfsec: run tfsec scan (requires tfsec installed: brew install tfsec)
tfsec:
	@command -v tfsec >/dev/null 2>&1 || { echo "tfsec not installed — brew install tfsec"; exit 1; }
	tfsec .

## tflint: run tflint (requires tflint installed: brew install tflint)
tflint:
	@command -v tflint >/dev/null 2>&1 || { echo "tflint not installed — brew install tflint"; exit 1; }
	tflint --recursive

## state-list: list every resource address in the current state
state-list:
	$(TF) state list

## state-mv: example state move; override SRC and DST on the CLI
##   make state-mv SRC=aws_instance.old DST=aws_instance.new
state-mv:
	@if [ -z "$(SRC)" ] || [ -z "$(DST)" ]; then \
		echo "Usage: make state-mv SRC=<address> DST=<address>"; \
		echo "Prefer a 'moved {}' block in HCL when the change is reviewable."; \
		exit 1; \
	fi
	$(TF) state mv $(SRC) $(DST)

## import-example: scaffold resource code from an `import {}` block via -generate-config-out
import-example:
	@echo "1. Add an `import {}` block to main.tf pointing at the existing AWS resource."
	@echo "2. Run: $(TF) plan -generate-config-out=generated.tf"
	@echo "3. Review generated.tf, fold its content into your modules, then re-run plan."

## lockfile-multiplatform: pre-hash AWS provider for Linux + macOS CI matrices
lockfile-multiplatform:
	$(TF) providers lock \
		-platform=linux_amd64 \
		-platform=linux_arm64 \
		-platform=darwin_amd64 \
		-platform=darwin_arm64
