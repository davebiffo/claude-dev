#!/bin/bash

function log () {
  echo "claude-dev-init: $1"
}

function create_user () {
    log "creating user $docker_user with uid $docker_user_uid"

    groupadd -g $docker_user_uid $docker_user
    useradd -u $docker_user_uid -g $docker_user_uid -ms /bin/bash -d /home/$docker_user $docker_user

    echo "$docker_user ALL=(ALL) NOPASSWD: ALL" >> /etc/sudoers

    log "user created successfully"
}

# Fix hostname resolution for sudo
HOSTNAME=$(hostname)
if ! grep -q "$HOSTNAME" /etc/hosts; then
    echo "127.0.0.1 $HOSTNAME" >> /etc/hosts
fi

# Make /root readable so user can access mounted directories via symlinks
chmod 755 /root

# Create the user
create_user

# Ensure git credential cache directory exists with correct ownership
mkdir -p /home/$docker_user/.cache
chown $docker_user:$docker_user /home/$docker_user/.cache

# Set up home directory links if mounted configs exist
if [ -f "/root/.gitconfig" ]; then
    cp /root/.gitconfig /home/$docker_user/.gitconfig
    chown $docker_user:$docker_user /home/$docker_user/.gitconfig
fi

if [ -d "/root/.ssh" ]; then
    ln -s /root/.ssh /home/$docker_user/.ssh
    chown -h $docker_user:$docker_user /home/$docker_user/.ssh
fi

if [ -d "/root/.aws" ]; then
    ln -s /root/.aws /home/$docker_user/.aws
    chown -h $docker_user:$docker_user /home/$docker_user/.aws
fi

if [ -f "/root/.claude.json" ]; then
    ln -s /root/.claude.json /home/$docker_user/.claude.json
    chown -h $docker_user:$docker_user /home/$docker_user/.claude.json
fi

if [ -d "/root/.claude" ]; then
    ln -s /root/.claude /home/$docker_user/.claude
    chown -h $docker_user:$docker_user /home/$docker_user/.claude
fi

# If Claude is mounted from host, create a wrapper link
if [ -d "/root/.local/share/claude" ]; then
    mkdir -p /home/$docker_user/.local/share
    ln -s /root/.local/share/claude /home/$docker_user/.local/share/claude
    mkdir -p /home/$docker_user/.local/bin
    ln -s /usr/local/bin/claude /home/$docker_user/.local/bin/claude 2>/dev/null || true
    chown -R $docker_user:$docker_user /home/$docker_user/.local
fi

# Check AWS credentials availability and freshness
log "Checking AWS credentials..."
AWS_CREDS="/home/$docker_user/.aws/credentials"
AWS_CREDS_FRESH=false

if [ ! -f "$AWS_CREDS" ]; then
    echo ""
    echo "WARNING: No AWS credentials found at $AWS_CREDS"
    echo ""
else
    CREDS_AGE=$(($(date +%s) - $(stat -c %Y "$AWS_CREDS" 2>/dev/null || echo 0)))
    if [ $CREDS_AGE -gt 3600 ]; then
        HOURS=$((CREDS_AGE / 3600))
        echo ""
        echo "WARNING: AWS credentials are $HOURS hour(s) old and may have expired"
        echo ""
    else
        log "AWS credentials are fresh (updated within the last hour)"
        AWS_CREDS_FRESH=true
    fi
fi

# Detect and export AWS region
detect_region() {
    if [ -n "$AWS_REGION" ]; then
        echo "$AWS_REGION"
        return
    fi
    if [ -n "$AWS_DEFAULT_REGION" ]; then
        echo "$AWS_DEFAULT_REGION"
        return
    fi

    local config_region=$(gosu $docker_user aws configure get region 2>/dev/null)
    if [ -n "$config_region" ]; then
        echo "$config_region"
        return
    fi

    if [ -f "$AWS_CREDS" ]; then
        local cred_region=$(grep -i "^region" "$AWS_CREDS" | head -n1 | awk -F'=' '{print $2}' | tr -d ' #' 2>/dev/null)
        if [ -n "$cred_region" ]; then
            echo "$cred_region"
            return
        fi
    fi

    echo "us-east-1"
}

DETECTED_REGION=$(detect_region)
export AWS_REGION=$DETECTED_REGION
export AWS_DEFAULT_REGION=$DETECTED_REGION
log "Detected AWS region: $DETECTED_REGION"

# Configure Claude Code environment in .bashrc
log "Configuring Claude Code environment"
cat >> /home/$docker_user/.bashrc << EOF

# Claude Code configuration
export ANTHROPIC_AUTH_TOKEN="${ANTHROPIC_AUTH_TOKEN}"
export PATH="\$HOME/.local/bin:\$HOME/.claude/skills/bin:\$PATH"
export CLAUDE_CODE_ENABLE_TELEMETRY="${CLAUDE_CODE_ENABLE_TELEMETRY:-0}"
export ANTHROPIC_MODEL="${ANTHROPIC_MODEL:-bedrock-sonnet-4.5}"
export ANTHROPIC_SMALL_FAST_MODEL="${ANTHROPIC_SMALL_FAST_MODEL:-bedrock-haiku-4.5}"
export ANTHROPIC_BASE_URL="${ANTHROPIC_BASE_URL}"
export ENABLE_PROMPT_CACHING_1H_BEDROCK="${ENABLE_PROMPT_CACHING_1H_BEDROCK:-true}"

# AWS region (detected at container startup)
export AWS_REGION="$DETECTED_REGION"
export AWS_DEFAULT_REGION="$DETECTED_REGION"
EOF

chown $docker_user:$docker_user /home/$docker_user/.bashrc

# Configure Git URL redirects dynamically
log "Configuring Git URL redirects..."
REDIRECT_COUNT=0

for var_name in $(compgen -e | grep "^GIT_REDIRECT_"); do
    redirect_config="${!var_name}"

    if [[ "$redirect_config" =~ ^([^|]+)\|([^|]+)$ ]]; then
        source_url="${BASH_REMATCH[1]}"
        token_var_name="${BASH_REMATCH[2]}"
        token_value="${!token_var_name}"

        if [ -n "$token_value" ]; then
            source_host="${source_url#https://}"
            log "  Configuring redirect: $source_url -> (using $token_var_name)"
            git config --system url."https://${token_value}@${source_host}".insteadOf "https://${source_host}"
            ((REDIRECT_COUNT++))
        else
            log "  WARNING: $var_name references $token_var_name but it is not set"
        fi
    else
        log "  WARNING: $var_name has invalid format (expected: source_url|token_var_name)"
    fi
done

if [ $REDIRECT_COUNT -eq 0 ]; then
    log "  No Git redirects configured"
else
    log "  Configured $REDIRECT_COUNT Git URL redirect(s)"
fi

# Read git identity from mounted .gitconfig
if [ -f "/root/.gitconfig" ]; then
    GIT_USER_NAME=$(git config --file /root/.gitconfig user.name 2>/dev/null)
    GIT_USER_EMAIL=$(git config --file /root/.gitconfig user.email 2>/dev/null)

    if [ -n "$GIT_USER_NAME" ] && [ -n "$GIT_USER_EMAIL" ]; then
        log "Configuring git identity from host: $GIT_USER_NAME <$GIT_USER_EMAIL>"
        git config --system user.name "$GIT_USER_NAME"
        git config --system user.email "$GIT_USER_EMAIL"
    else
        log "WARNING: Git user.name or user.email not found in mounted .gitconfig"
    fi
else
    log "WARNING: /root/.gitconfig not mounted - git identity not configured"
fi

# Startup menu
show_menu() {
    echo ""
    echo "========================================"
    echo "  Claude Dev Container"
    echo "========================================"
    echo ""
    echo "  1) Bash"
    echo "  2) Claude Code"
    echo ""
    read -p "Select option (1-2): " CHOICE
    echo ""
}

run_eks_setup() {
    gosu $docker_user bash -c "source /home/$docker_user/.bashrc && export WORKSPACE=$WORKSPACE && /usr/local/bin/setup-eks-access.sh"
}

cd $WORKSPACE
export WORKSPACE

EKS_DETECT="${EKS_DETECT:-PROMPT}"

eks_account_changed() {
    local current_account
    current_account=$(gosu $docker_user aws sts get-caller-identity --query Account --output text 2>/dev/null)
    [ -z "$current_account" ] && return 1  # no creds, treat as unchanged

    local skill_account
    skill_account=$(grep -oP '(?<=\*\*AWS Account\*\*: )\S+' /root/.claude/skills/eks/SKILL.md 2>/dev/null)

    if [ -z "$skill_account" ]; then
        echo "  No EKS skill found - connected account: $current_account"
        return 0  # no skill yet, needs setup
    fi

    if [ "$current_account" != "$skill_account" ]; then
        echo "  EKS skill account ($skill_account) differs from connected account ($current_account)"
        return 0  # account changed, needs setup
    fi

    log "EKS skills current for account $current_account"
    return 1  # same account, no setup needed
}

case "$EKS_DETECT" in
    SKIP)
        log "EKS_DETECT=SKIP: Starting bash"
        exec gosu $docker_user /bin/bash --rcfile /home/$docker_user/.bashrc -i
        ;;
    ALWAYS)
        if [ "$AWS_CREDS_FRESH" = true ] && eks_account_changed; then
            log "EKS_DETECT=ALWAYS: Running EKS setup..."
            run_eks_setup
        else
            log "EKS_DETECT=ALWAYS: EKS skills already current, skipping"
        fi
        ;;
    PROMPT|*)
        if [ "$AWS_CREDS_FRESH" = true ] && eks_account_changed; then
            echo ""
            read -p "Run EKS setup for this AWS account? (y/n): " EKS_CHOICE
            if [ "$EKS_CHOICE" = "y" ] || [ "$EKS_CHOICE" = "Y" ]; then
                run_eks_setup
            fi
        fi
        ;;
esac

show_menu

case "$CHOICE" in
    1)
        log "Starting bash shell"
        exec gosu $docker_user /bin/bash --rcfile /home/$docker_user/.bashrc -i
        ;;
    2)
        log "Starting Claude Code..."

        if [ -f "/home/$docker_user/.claude/settings.json" ]; then
            if grep -q '"defaultMode"[[:space:]]*:[[:space:]]*"auto"' /home/$docker_user/.claude/settings.json; then
                echo "Auto mode is enabled"
            else
                echo "Auto mode is NOT enabled (use /auto to enable)"
            fi
        fi
        echo ""

        exec gosu $docker_user /bin/bash --rcfile /home/$docker_user/.bashrc -ic 'claude'
        ;;
    *)
        log "Starting bash shell"
        exec gosu $docker_user /bin/bash --rcfile /home/$docker_user/.bashrc -i
        ;;
esac
