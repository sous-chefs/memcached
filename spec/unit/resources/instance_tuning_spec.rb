# frozen_string_literal: true

require 'spec_helper'

describe 'memcached instance tuning' do
  platform 'ubuntu', '24.04'
  step_into :memcached_instance
  include_context 'memcached_stubs'

  context 'with custom service settings' do
    recipe do
      memcached_instance 'edge' do
        install false
        group 'edge-cache'
        memory_max 256
        restart_delay 0
        socket_mode '750'
        listen %w(127.0.0.1 127.0.0.2)
        protocol 'ascii'
        listen_backlog 512
        requests_per_event 10
        slab_growth_factor 1.3
        minimum_chunk_size 64
        disable_evictions true
        disable_flush_all true
        disable_dumping true
      end
    end

    let(:unit) { chef_run.systemd_unit('memcached_edge.service').content }

    it 'omits the socket permissions flag for a network listener' do
      expect(unit).not_to include(' -a 750')
    end

    it 'sets a memory ceiling and accepts zero restart delay' do
      expect(unit).to include("MemoryMax=256M\n", "RestartSec=0\n")
    end

    it 'sets the explicit service group even with externally managed accounts' do
      expect(unit).to include("Group=edge-cache\n")
    end

    it 'binds multiple addresses and controls protocol and connection scheduling' do
      expect(unit).to include('-l 127.0.0.1 -l 127.0.0.2', '-B ascii', '-b 512', '-R 10')
    end

    it 'tunes slab allocation and eviction' do
      expect(unit).to include('-f 1.3', '-n 64', '-M')
    end

    it 'can disable flushing and cache inspection' do
      expect(unit).to include('-F', '-X')
    end
  end

  context 'with a socket' do
    recipe do
      memcached_instance 'local' do
        listen %w(127.0.0.1 127.0.0.2)
        socket '/run/memcached/local.sock'
      end
    end

    it 'leaves defaults unchanged and suppresses TCP and UDP flags' do
      unit = chef_run.systemd_unit('memcached_local.service').content
      expect(unit).to include("-s /run/memcached/local.sock -v\n")
      expect(unit).not_to match(/ -[lUpBbRfnMFX]\b/)
      expect(unit).not_to include("\nGroup=", 'MemoryMax=', 'RestartSec=')
    end

    it 'rejects invalid tuning values' do
      instance = chef_run.find_resource(:memcached_instance, 'local')
      [[:memory_max, 0], [:restart_delay, -1], [:listen, []], [:protocol, 'other'], [:slab_growth_factor, 1.0], [:requests_per_event, 0],
       [:minimum_chunk_size, -1], [:listen_backlog, 0]].each do |key, value|
        expect { instance.public_send(key, value) }.to raise_error(Chef::Exceptions::ValidationFailed)
      end
    end
  end
end
