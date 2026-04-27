# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Component Overview

This is a self-contained Docker development container that provides a consistent environment for working with Terraform, AWS CLI, kubectl, and Claude Code. This is a general-purpose development environment.

## Quick Start

### First Time Setup

1. **Create and configure environment file:**
   ```bash
   cp .claude-dev-docker.env.example ~/.claude-dev-docker.env
   chmod 600 ~/.claude-dev-docker.env
   # Edit ~/.claude-dev-docker.env with your tokens and settings
   ```

2. **Build the image:**
   ```bash
   ./build-docker-image.sh
   ```

3. **Run the container:**
   ```bash
   ./claude-dev.sh
   ```

### Daily Usage

From any working directory:
```bash
/path/to/claude-dev-docker/claude-dev.sh
```

The container automatically mounts your current directory at `/workspace`.

## Key Architecture

### Entry Point Flow

Container startup follows this sequence:

1. **`claude-dev.sh`** (launcher on host):
   - Checks if container already running → attach to it
   - Reads `EKS_DETECT` from env file and optionally runs `setup-eks-access.sh` on the host
   - Starts new container with mounts, env file, and skills directory

2. **`container-init.sh`** (ENTRYPOINT):
   - Creates user inside container matching host UID
   - Links mounted configs (~/.gitconfig, ~/.ssh, ~/.aws, ~/.claude)
   - Checks AWS credential freshness (warns if >1 hour old)
   - Detects AWS region (from env vars, aws config, or credentials file)
   - Configures Git URL redirects for GitLab access
   - Shows menu: Bash or Claude Code (skipped if EKS_DETECT=SKIP)

3. **`setup-eks-access.sh`** (optional, runs on HOST before container launch):
   - Called by `claude-dev.sh` when EKS_DETECT=ALWAYS or user opts in
   - Detects EKS clusters in AWS account
   - Writes `kubectl-bastion` and `eks-shell` to `skills/bin/`
   - Generates `skills/eks/SKILL.md` from template with account-specific values
   - Clears stale EKS skills when no clusters found in this account

### Skills System

Claude Code skills live in the `skills/` directory of this project. They are:
- Mounted into the container at `/root/.claude/skills` at runtime
- Available locally via a symlink: `~/.claude/skills` → `path/to/claude-dev-docker/skills/`

To set up the local symlink (one-time):
```bash
ln -s /path/to/claude-dev-docker/skills ~/.claude/skills
```

Generated skills files (account-specific, gitignored):
- `skills/eks/SKILL.md` — EKS connection details for current AWS account
- `skills/bin/kubectl-bastion` — kubectl wrapper via SSM bastion
- `skills/bin/eks-shell` — interactive shell on bastion

Both `skills/bin/` scripts are added to `$PATH` inside the container via `.bashrc`.

### Configuration System

All user-specific configuration lives in `~/.claude-dev-docker.env` on the host. This file contains:

- **GitLab tokens**: `MY_GITLAB_TOKEN=username:token`
- **Git redirects**: Dynamically configured with `GIT_REDIRECT_N=url|token_var` pattern
- **Claude/Anthropic settings**: API tokens and model configuration
- **Container behavior**: `EKS_DETECT` controls EKS setup behavior (SKIP/PROMPT/ALWAYS)

The redirect system works by:
1. Finding all `GIT_REDIRECT_*` environment variables in the env file
2. Parsing each as `source_url|token_env_var_name`
3. Looking up the token value from another env var
4. Configuring git with `url."https://token@host".insteadOf "https://host"`

This allows the same token to be used for multiple URLs, and new GitLab instances can be added without modifying container code.

### AWS Region Detection

The container automatically detects AWS region at startup in this priority order:
1. `AWS_REGION` environment variable
2. `AWS_DEFAULT_REGION` environment variable
3. AWS config file (`aws configure get region`)
4. Credentials file (searches for `region=` line)
5. Falls back to `us-east-1`

The detected region is exported and written to `.bashrc`.

### UID Mapping Pattern

The container creates a non-root user at runtime with the same UID as the host user. This ensures:
- Files created in mounted volumes have correct ownership
- No permission issues between host and container
- User can sudo inside container without password

## Building the Container

```bash
./build-docker-image.sh
```

Build includes:
- Terraform (via tfenv: versions 0.13.4, 0.13.5, 0.15.4, 1.6.3 - default to 1.6.3)
- AWS CLI v2
- AWS Session Manager plugin (for SSM)
- kubectl
- Claude Code CLI (npm global install)
- yamllint (for analyzing pipeline YAML files)
- Node.js 20.x (required for Claude Code)

## Running the Container

### Container Reuse

The launcher script (`claude-dev.sh`) checks if a container with the same name is already running:
- **Running**: Attaches to existing container
- **Not running**: Creates new ephemeral container (--rm flag)

Container name format: `{directory_name}-claude-dev-docker`

### What Gets Mounted

From host to container:
- Current directory → `/workspace`
- `~/.gitconfig` → Git identity (read-only behavior)
- `~/.ssh` → SSH keys for git operations
- `~/.aws` → AWS credentials
- `~/.claude.json` → Claude config
- `~/.claude` → Claude session data
- `~/.local/share/claude` → Claude binary (read-only)
- `skills/` → Claude skills (mounted at `/root/.claude/skills`)

### EKS Setup Behavior

Controlled by `EKS_DETECT` in `~/.claude-dev-docker.env`:

- **SKIP**: Skip EKS setup and startup menu (fastest, ~2s startup)
- **PROMPT** (default): Ask before container launch whether to run EKS setup
- **ALWAYS**: Run EKS setup automatically before each container launch

EKS setup runs on the **host** (not inside the container), writing account-specific skill files to `skills/`. These are then available inside the container via the mount.

Run manually: `./setup-eks-access.sh` from the project directory.

## Common Development Tasks

### Refreshing AWS Credentials

AWS credentials expire (typically after a few hours). The container checks credential freshness at startup and warns if >1 hour old.

To refresh:
```bash
# Exit container (Ctrl+D or exit)
# Run your authentication script to get fresh credentials into ~/.aws
# Restart container:
./claude-dev.sh
```

### Adding New GitLab Instances

To add access to a new GitLab instance, edit `~/.claude-dev-docker.env`:

```bash
# 1. Define token (or reuse existing):
NEW_GITLAB_TOKEN=username:glpat-xxxxx

# 2. Add redirect (use next available number):
GIT_REDIRECT_4=https://new-gitlab.example.com/|NEW_GITLAB_TOKEN
```

Changes take effect on next container start (exit and restart).

### Switching Terraform Versions

The container has multiple Terraform versions installed via tfenv:

```bash
# Inside container:
tfenv list
tfenv use 0.13.5
terraform version
```

### Using with EKS/Kubernetes

If you need kubectl, Helm, or Terraform operations against EKS:

1. Ensure valid AWS credentials
2. Run EKS setup: `./setup-eks-access.sh` (from project directory)
3. Start the container — `skills/bin/kubectl-bastion` and `eks-shell` are in `$PATH`

### Network and Security

- Uses `--network="host"` for direct access to host services
- Container is ephemeral (`--rm`) and removed on exit
- User has sudo access inside container
- SSH keys and credentials are mounted from host
