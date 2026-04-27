FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# Install everything in minimal layers
RUN apt-get update && apt-get install -y \
    curl unzip git vim jq ca-certificates sudo make wget gosu python3-pip \
    && rm -rf /var/lib/apt/lists/*

# Install yamllint - used by Claude and user to analyze pipeline code (buildspec, GitLab CI, etc.)
RUN pip3 install yamllint

# Install AWS Session Manager plugin for SSM
RUN curl "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_64bit/session-manager-plugin.deb" -o "session-manager-plugin.deb" \
    && dpkg -i session-manager-plugin.deb \
    && rm session-manager-plugin.deb

# Install AWS CLI v2
RUN curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip" \
    && unzip awscliv2.zip \
    && ./aws/install \
    && rm -rf aws awscliv2.zip

# Install kubectl
RUN curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" \
    && install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl \
    && rm kubectl

RUN git clone https://github.com/tfutils/tfenv.git ~/.tfenv \
    && $HOME/.tfenv/bin/tfenv install 0.15.4 \
    && $HOME/.tfenv/bin/tfenv install 0.13.4 \ 
    && $HOME/.tfenv/bin/tfenv install 0.13.5 \ 
    && $HOME/.tfenv/bin/tfenv install 1.6.3 
RUN ln -s /root/.tfenv/bin/* /usr/local/bin && tfenv use 1.6.3
RUN chmod -R 777  /usr/local/bin /root


# Install Node.js (Version 18+ is required for claude)
RUN curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y nodejs

# Install Claude Code CLI globally
RUN npm install -g @anthropic-ai/claude-code

# Copy entrypoint script
COPY container-init.sh /usr/local/bin/container-init.sh
RUN chmod +x /usr/local/bin/container-init.sh

# Set workspace
ENV WORKSPACE=/workspace
WORKDIR /workspace

# Entrypoint creates user at runtime
ENTRYPOINT ["/usr/local/bin/container-init.sh"]
