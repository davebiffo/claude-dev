---
name: eks
description: Query EKS cluster via bastion - run kubectl commands through SSM or show cluster info
---

#!/bin/bash
# Smart EKS skill for Claude Code
# Usage:
#   /eks                    → Show EKS configuration and available commands
#   /eks get pods           → Execute: kubectl-bastion get pods
#   /eks shell              → Open interactive shell on bastion
#   /eks info               → Show detailed cluster information

# Source EKS session config if available
if [ -f "$HOME/.eks-session/config" ]; then
    source "$HOME/.eks-session/config"
fi

# Check if EKS is configured
if [ -z "$EKS_CLUSTER_NAME" ]; then
    echo "❌ EKS not configured in this container"
    echo ""
    echo "EKS configuration is set up automatically when the container starts."
    echo "If you're seeing this, the setup may have been skipped or failed."
    echo ""
    echo "To reconfigure, exit and restart the container."
    exit 1
fi

# No arguments - show configuration
if [ $# -eq 0 ]; then
    echo "EKS Cluster Configuration"
    echo "========================="
    echo ""
    echo "  Cluster:  $EKS_CLUSTER_NAME"
    echo "  Region:   $EKS_REGION"
    echo "  Account:  $EKS_ACCOUNT_ID"
    echo "  Bastion:  $EKS_BASTION_ID"
    echo ""
    echo "Available Commands:"
    echo "  /eks get pods              → Run kubectl via bastion"
    echo "  /eks get nodes             → List cluster nodes"
    echo "  /eks get deployments -A    → List all deployments"
    echo "  /eks shell                 → Interactive shell on bastion"
    echo "  /eks info                  → Detailed cluster info"
    echo ""
    echo "Note: All kubectl commands route through bastion via SSM"
    echo "      (2-3 second delay per command)"
    exit 0
fi

# Special commands
case "$1" in
    shell)
        echo "Opening interactive shell on bastion..."
        echo "kubectl is pre-configured for cluster: $EKS_CLUSTER_NAME"
        echo ""
        exec aws ssm start-session \
            --target "$EKS_BASTION_ID" \
            --region "$EKS_REGION" \
            --document-name AWS-StartInteractiveCommand \
            --parameters command="aws eks update-kubeconfig --name $EKS_CLUSTER_NAME --region $EKS_REGION 2>/dev/null && echo '✓ kubectl configured' && bash"
        ;;
    
    info)
        echo "EKS Cluster Information"
        echo "======================="
        echo ""
        echo "Configuration:"
        echo "  Cluster:  $EKS_CLUSTER_NAME"
        echo "  Region:   $EKS_REGION"
        echo "  Account:  $EKS_ACCOUNT_ID"
        echo "  Bastion:  $EKS_BASTION_ID"
        echo ""
        
        echo "Querying cluster status..."
        echo ""
        
        # Get node count
        kubectl-bastion get nodes --no-headers 2>/dev/null | head -n 20 &
        NODE_PID=$!
        
        # Get namespace count
        kubectl-bastion get namespaces --no-headers 2>/dev/null | wc -l &
        NS_PID=$!
        
        # Wait for results
        wait $NODE_PID
        NODES=$(jobs -p | wc -l)
        
        wait $NS_PID
        
        echo ""
        echo "For detailed queries, use:"
        echo "  /eks get nodes"
        echo "  /eks get deployments --all-namespaces"
        echo "  /eks get pods --all-namespaces"
        ;;
    
    *)
        # Execute kubectl-bastion with all arguments
        exec kubectl-bastion "$@"
        ;;
esac
