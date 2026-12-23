# frozen_string_literal: true

apt_update 'update' if platform_family?('debian')

memcached_instance 'web_cache' do
  listen %w(127.0.0.1 127.0.0.2)
  memory_max 256
  restart_delay 5
  protocol 'ascii'
  listen_backlog 512
  requests_per_event 10
  slab_growth_factor 1.3
  minimum_chunk_size 64
  disable_evictions true
  disable_flush_all true
  port 11_212
  udp_port 11_212
  memory 64
  action [:create, :enable, :start]
end

user 'memcached_other_user'
user 'memcached_painful_cache'

memcached_instance_systemd 'backend_cache' do
  port 11_213
  udp_port 11_213
  memory 64
  ulimit 31_337
  threads 10
  user 'memcached_other_user'
  action [:create, :enable, :start]
end

memcached_instance 'painful_cache' do
  port 11_214
  udp_port 11_214
  memory 64
  ulimit 31_337
  threads 10
  user 'memcached_painful_cache'
  action [:create, :enable, :start]
end

memcached_instance 'socket' do
  socket '/var/run/memcached/socket'
  socket_mode '750'
  action [:create, :enable, :start]
end
