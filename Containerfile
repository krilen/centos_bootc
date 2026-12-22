FROM quay.io/centos-bootc/centos-bootc:stream10

# Basic server administration tools
RUN dnf -y install openssh-server openssh-clients vim-enhanced curl wget bash-completion bind-utils chrony qemu-guest-agent && dnf clean all

# Enable services at boot
RUN systemctl enable sshd.service \
    && systemctl enable chronyd.service \
    && systemctl enable qemu-guest-agent.service

# Set the system timezone
RUN ln -sf /usr/share/zoneinfo/Europe/Stockholm /etc/localtime

# Identify our custom image
LABEL org.opencontainers.image.title="CentOS Stream 10 bootc server"
LABEL org.opencontainers.image.description="My first custom CentOS bootc server"


