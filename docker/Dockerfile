# Runner image: everything needed to provision infra and run the pipeline,
# so the host only needs Docker Desktop + a LocalStack account -- no local
# Terraform, Python, dbt, or tfsec install required.

FROM python:3.11-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
        curl gnupg unzip lsb-release ca-certificates make \
    && curl -fsSL https://apt.releases.hashicorp.com/gpg | gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
        > /etc/apt/sources.list.d/hashicorp.list \
    && apt-get update && apt-get install -y --no-install-recommends terraform \
    && rm -rf /var/lib/apt/lists/*

# tfsec, pinned to the same version already verified against this repo
# (v1.28.14) so `make lint` behaves identically inside the container.
RUN curl -fsSL -o /usr/local/bin/tfsec \
        https://github.com/aquasecurity/tfsec/releases/download/v1.28.14/tfsec-linux-amd64 \
    && chmod +x /usr/local/bin/tfsec

WORKDIR /workspace

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Deliberately no ENTRYPOINT. With `ENTRYPOINT ["bash"]`, every command
# passed via `docker compose run` or `command:` gets appended as arguments TO
# bash -- so passing "bash <script>" (as the Makefile's demo-lint target
# does) became `bash bash <script>`, i.e. bash trying to read the real
# /usr/bin/bash ELF binary as a script, which is exactly bash's "cannot
# execute binary file" error. No entrypoint means `command:`/CLI args are
# the whole exec argv, so "bash <script>" runs as plain "bash <script>".
