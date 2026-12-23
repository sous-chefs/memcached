# frozen_string_literal: true

provides :memcached_instance
unified_mode true
provides :memcached_instance_systemd # legacy name

include Memcached::Helpers

property :instance_name, String, name_property: true
property :package_name, String, default: 'memcached'
property :package_version, String
property :install, [true, false], default: true
property :memory_max, Integer, callbacks: { 'must be positive' => proc(&:positive?) }
property :restart_delay, Integer, callbacks: { 'must be nonnegative' => proc { |n| n >= 0 } }
property :memory, [Integer, String], default: 64
property :port, [Integer, String], default: 11_211
property :udp_port, [Integer, String], default: 11_211
property :listen, [String, Array], default: '0.0.0.0',
                                   callbacks: { 'must provide at least one listen address' => proc { |v| !Array(v).empty? && Array(v).all? { |address| address.is_a?(String) && !address.strip.empty? } } }
property :protocol, String, equal_to: %w(auto ascii binary)
property :listen_backlog, Integer, callbacks: { 'must be positive' => proc(&:positive?) }
property :requests_per_event, Integer, callbacks: { 'must be positive' => proc(&:positive?) }
property :slab_growth_factor, [Float, Integer], callbacks: { 'must exceed one' => proc { |v| v.finite? && v > 1 } }
property :minimum_chunk_size, Integer, callbacks: { 'must be positive' => proc(&:positive?) }
property :disable_evictions, [true, false], default: false
property :disable_flush_all, [true, false], default: false
property :disable_dumping, [true, false], default: false
property :socket, String, default: ''
property :socket_mode, String, default: ''
property :maxconn, [Integer, String], default: 1024
property :user, String, default: lazy { service_user }
property :group, String
property :binary_path, String
property :threads, [Integer, String]
property :max_object_size, String, default: '1m'
property :experimental_options, Array, default: []
property :extra_cli_options, Array, default: []
property :ulimit, [Integer, String], default: 1024
property :log_dir, String, default: '/var/log/memcached'
property :run_dir, String, default: '/var/run/memcached'
property :disable_default_instance, [true, false], default: true
property :remove_default_config, [true, false], default: true
property :no_restart, [true, false], default: false
property :log_level, String, equal_to: %w(info debug trace none), default: 'info'

default_action :create

action :create do
  create_instance
end

action :delete do
  delete_instance
end

action :remove do
  delete_instance
end

action :start do
  create_instance

  service memcached_instance_name do
    action :start
  end
end

action :stop do
  service memcached_instance_name do
    action :stop
  end
end

action :restart do
  service memcached_instance_name do
    action :restart
  end
end

action :disable do
  service memcached_instance_name do
    action :disable
  end
end

action :enable do
  create_instance

  service memcached_instance_name do
    action :enable
  end
end

action_class do
  include Memcached::Helpers

  def create_instance
    install_memcached if new_resource.install && !new_resource.binary_path
    create_instance_user if new_resource.install && !new_resource.binary_path

    # Disable the default memcached service to avoid port conflicts + wasted memory
    disable_default_memcached_instance

    # cleanup default configs to avoid confusion
    remove_default_memcached_configs

    # RHEL7 and Centos 7 do not support those additional security flags
    security_flags_support =
      unless platform_family?('rhel')
        <<-EOF.gsub(/^\s+/, '')
        RestrictNamespaces=true
        RestrictRealtime=true
        ProtectControlGroups=true
        ProtectKernelTunables=true
        ProtectKernelModules=true
        MemoryDenyWriteExecute=true
        EOF
      end

    service memcached_instance_name do
      action :nothing
    end

    systemd_unit "#{memcached_instance_name}.service" do
      content <<-EOF.gsub(/^ {6}/, '')
      [Unit]
      Description=memcached instance #{memcached_instance_name}
      After=network.target

      [Service]
      User=#{new_resource.user}#{"\nGroup=#{new_resource.group}" if new_resource.group}
      LimitNOFILE=#{new_resource.ulimit}#{"\nMemoryMax=#{new_resource.memory_max}M" if new_resource.memory_max}
      ExecStart=#{binary_path} #{cli_options}
      Restart=on-failure#{"\nRestartSec=#{new_resource.restart_delay}" if new_resource.restart_delay}

      # Various security configurations from:
      # https://github.com/memcached/memcached/blob/master/scripts/memcached.service
      PrivateTmp=true
      ProtectSystem=full
      NoNewPrivileges=true
      PrivateDevices=true
      CapabilityBoundingSet=CAP_SETGID CAP_SETUID CAP_SYS_RESOURCE
      RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
      #{security_flags_support}

      [Install]
      WantedBy=multi-user.target
      EOF
      notifies :restart, "service[#{memcached_instance_name}]", :immediately unless new_resource.no_restart
      action :create
    end
  end

  def install_memcached
    memcached_install new_resource.package_name do
      package_name new_resource.package_name
      package_version new_resource.package_version
      user service_user
      group service_group
      log_dir new_resource.log_dir
      run_dir new_resource.run_dir
      action :create
    end
  end

  def create_instance_user
    return if new_resource.user == service_user && service_group_name == service_group

    group service_group_name do
      system true
      only_if { new_resource.group }
    end

    user new_resource.user do
      system true
      manage_home false
      gid service_group_name
      home '/nonexistent'
      comment 'Memcached'
      shell '/bin/false'
      action [:create, :lock]
    end
  end

  def delete_instance
    service memcached_instance_name do
      action [:stop, :disable]
    end

    systemd_unit "#{memcached_instance_name}.service" do
      action :delete
    end
  end
end
