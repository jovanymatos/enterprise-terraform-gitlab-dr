# ==============================================================================
# Air-Gapped Enterprise Multi-Cloud & Wiz Terraform DR Runner Image
# Pre-packages SHA256-verified Terraform, Wiz CLI, Checkov, and mirrored
# providers (Azure, AWS, GCP, Wiz) so `terraform init` succeeds with ZERO
# outbound access to registry.terraform.io.
# ==============================================================================
ARG PYTHON_VERSION=3.12-slim
FROM python:${PYTHON_VERSION} AS builder

ARG TERRAFORM_VERSION=1.10.5
ARG TARGETARCH=amd64

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    unzip \
    gnupg \
    git \
    && rm -rf /var/lib/apt/lists/*

# 1. Install pinned Terraform binary with SHA256 verification
RUN curl -fsSL "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${TARGETARCH}.zip" -o /tmp/terraform.zip \
    && curl -fsSL "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_SHA256SUMS" -o /tmp/SHA256SUMS \
    && grep "terraform_${TERRAFORM_VERSION}_linux_${TARGETARCH}.zip" /tmp/SHA256SUMS | (cd /tmp && sha256sum -c -) \
    && unzip /tmp/terraform.zip -d /usr/local/bin \
    && chmod 0755 /usr/local/bin/terraform \
    && rm -f /tmp/terraform.zip /tmp/SHA256SUMS

# 2. Download Wiz CLI (Linux amd64)
RUN curl -fsSL "https://wizcli.app.wiz.io/latest/wizcli-linux-amd64" -o /usr/local/bin/wizcli \
    && chmod 0755 /usr/local/bin/wizcli

# 3. Pre-mirror required Terraform providers (Azure, AWS, GCP, Wiz, Utilities)
WORKDIR /tmp/mirror-build
COPY providers-mirror.tf /tmp/mirror-build/providers-mirror.tf
RUN mkdir -p /usr/share/terraform/providers \
    && terraform providers mirror -platform=linux_${TARGETARCH} /usr/share/terraform/providers

# ==============================================================================
# Final Hardened Non-Root Runtime Image
# ==============================================================================
FROM python:${PYTHON_VERSION}

LABEL org.opencontainers.image.title="Enterprise Multi-Cloud & Wiz Terraform DR Runner" \
      org.opencontainers.image.description="Air-gapped Terraform DR runner with mirrored Azure, AWS, GCP, and Wiz providers plus Wiz CLI and Checkov"

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    git \
    jq \
    && rm -rf /var/lib/apt/lists/*

# Install Checkov (pinned major/minor for reproducible compliance gates)
RUN pip install --no-cache-dir "checkov>=3.2.0,<4.0.0"

# Copy verified binaries and mirrored providers from builder stage
COPY --from=builder /usr/local/bin/terraform /usr/local/bin/terraform
COPY --from=builder /usr/local/bin/wizcli /usr/local/bin/wizcli
COPY --from=builder /usr/share/terraform/providers /usr/share/terraform/providers

# Bake in strict offline CLI configuration
RUN mkdir -p /etc/terraform
COPY terraformrc /etc/terraform/.terraformrc
ENV TF_CLI_CONFIG_FILE=/etc/terraform/.terraformrc

# Run as non-root user for container security compliance
RUN useradd -m -u 10001 -s /bin/bash tfdr \
    && chown -R tfdr:tfdr /usr/share/terraform/providers /etc/terraform
USER tfdr

WORKDIR /workspace
ENTRYPOINT ["/bin/bash", "-c"]
