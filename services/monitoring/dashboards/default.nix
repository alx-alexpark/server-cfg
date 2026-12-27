# Grafana's dashboards. Overview is the home page; the others go into one thing
# each, and are linked from it and along the top of every page. To add one, add it
# to the list here, and to ../homepage.nix if it should have a tile.
{ lib, datasource }:
let
  p = import ./panels.nix { inherit lib datasource; };
  inherit (p)
    query
    graph
    graphWith
    number
    table
    column
    columnWith
    colored
    mapped
    state
    states
    upOrDown
    health
    row
    section
    wide
    more
    open
    to
    ;

  idle = ''rate(node_cpu_seconds_total{mode="idle"}[$__rate_interval])'';
  realDisks = ''fstype!~"tmpfs|ramfs|overlay|squashfs|efivarfs|fuse.*"'';
  realPorts = ''device=~"en.*|eth.*|nic.*|wl.*"'';
  diskUse = extra: ''
    100 - 100 * min by (instance, device) (
      node_filesystem_avail_bytes{${realDisks}${extra}} / node_filesystem_size_bytes{${realDisks}${extra}}
    )
  '';
  allUp = ''max by (instance, job) (up{job!="service"})'';
  services = ''max by (instance) (probe_success{job="service"})'';

  # Every node reports the whole cluster, so each series is there once per node
  guests = ''max by (id, name) (pve_guest_info{template="0"})'';
  guest = metric: "max by (id) (${metric}) * on (id) group_left (name) ${guests}";
  byGuest = expr: "max by (name) (${expr})";
  thisGuest = metric: ''
    max by (id) (${metric}) * on (id) group_left () max by (id) (pve_guest_info{name="$guest"})
  '';
  node = metric: ''
    label_replace(max by (id) (${metric}), "node", "$1", "id", "node/(.*)")
  '';
  storage = ''
    label_replace(
      100 * max by (id) (pve_disk_usage_bytes{id=~"storage/.*"})
        / max by (id) (pve_disk_size_bytes{id=~"storage/.*"} > 0),
      "storage", "$1", "id", "storage/(.*)")
  '';

  # Dell gives each probe's name as a metric of its own
  named = probe: reading: ''
    ${reading}
      * on (instance, ${probe}chassisIndex, ${probe}Index)
        group_left (${probe}LocationName) ${probe}LocationName
  '';
  idracTemperatures = graph "Temperatures" "celsius" [
    # tenths of a degree
    (query "{{temperatureProbeLocationName}}" (named "temperatureProbe" "temperatureProbeReading / 10"))
  ];
  serverAir = ''
    max(
      temperatureProbeReading
        * on (instance, temperatureProbechassisIndex, temperatureProbeIndex)
          group_left () temperatureProbeLocationName{temperatureProbeLocationName=~".*Inlet.*"}
    ) / 10
  '';
  serverPower = ''
    amperageProbeReading * on (instance, amperageProbechassisIndex, amperageProbeIndex)
      group_left () amperageProbeLocationName{amperageProbeLocationName=~".*Pwr Consumption"}
  '';

  toHost = to "Open this host" "host" "var-instance=\${__field.labels.instance}&";
  toGuest = to "Open this VM" "guest" "var-guest=\${__field.labels.name}&";

  hostTable = table {
    title = "Hosts";
    key = "instance";
    keyTitle = "Host";
    link = to "Open this host" "host" "var-instance=\${__value.raw}&";
    columns = [
      (columnWith (mapped {
        "0" = state "Down" "red";
        "1" = state "Up" "green";
      }) "Status" "none" ''max by (instance) (up{job="node"})'')
      (columnWith (colored 70 90) "CPU" "percent" "100 - 100 * avg by (instance) (${idle})")
      (columnWith (colored 80 90) "Memory" "percent"
        "100 - 100 * max by (instance) (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)"
      )
      (columnWith (colored 80 90) "Fullest disk" "percent" "max by (instance) (${diskUse ""})")
      (columnWith (colored 75 85) "Hottest" "celsius" "max by (instance) (node_hwmon_temp_celsius)")
      (columnWith (colored 1 1) "Failed units" "none" ''sum by (instance) (node_systemd_unit_state{state="failed"})'')
      (column "Up for" "s" "max by (instance) (time() - node_boot_time_seconds)")
    ];
  };

  overview = p.dashboard {
    uid = "overview";
    title = "Overview";
    description = "Everything at a glance";
    rows = [
      (row 4 [
        (more "Which ones" "collection" (number { } "Services up" "none" [ (query "" "sum(${services})") ]))
        (more "Which ones" "collection" (number (p.limits 1 1) "Services down" "none" [
          (query "" "count(${services} == 0) or 0 * count(${services})")
        ]))
        (more "Server hardware" "hardware" (number (p.limits 30 35) "Air into the server" "celsius" [
          (query "" serverAir)
        ]))
        # Its only sensor besides the chips'
        (more "Switch" "switch" (number (p.limits 65 75) "Inside the switch" "celsius" [
          (query "" "max(omniswitch_board_celsius)")
        ]))
      ])
      (row 6 [
        (wide 8 {
          type = "alertlist";
          title = "Alerts";
          options = {
            viewMode = "list";
            groupMode = "default";
            maxItems = 20;
            sortOrder = 3;
            dashboardAlerts = false;
            stateFilter = {
              firing = true;
              pending = true;
              noData = false;
              normal = false;
              error = true;
            };
          };
        })
        (more "All hosts" "hosts" (
          open toHost (upOrDown "Hosts" [ (query "{{instance}}" ''max by (instance) (up{job="node"})'') ])
        ))
        (more "Monitoring" "collection" (
          upOrDown "Devices" [
            (query "{{instance}} ({{job}})" ''max by (instance, job) (up{job=~"proxmox|switch|idrac|ups"})'')
          ]
        ))
      ])
      (row 5 [
        (more "Proxmox" "proxmox" (
          open toGuest (upOrDown "VMs and containers" [ (query "{{name}}" (guest ''pve_up{id=~"(qemu|lxc)/.*"}'')) ])
        ))
      ])
      (row 10 [ (more "All hosts" "hosts" hostTable) ])
      (row 8 [
        (more "All hosts" "hosts" (
          open toHost (graph "CPU" "percent" [ (query "{{instance}}" "100 - 100 * avg by (instance) (${idle})") ])
        ))
        (more "All hosts" "hosts" (
          open toHost (graph "Hottest sensor" "celsius" [
            (query "{{instance}}" "max by (instance) (node_hwmon_temp_celsius)")
          ])
        ))
      ])
      (row 8 [
        (more "Proxmox" "proxmox" (
          open toGuest (graph "Busiest VMs" "percentunit" [
            (query "{{name}}" "topk(10, ${guest ''pve_cpu_usage_ratio{id=~"(qemu|lxc)/.*"}''})")
          ])
        ))
        (more "Proxmox" "proxmox" (p.full "Storage" "percent" [ (query "{{storage}}" "sort_desc(${storage})") ]))
      ])
      (row 8 [
        (more "Switch" "switch" (graph "Switch traffic" "bps" [
          (query "in" ''8 * sum(rate(ifHCInOctets{ifName=~"1/1/.*"}[$__rate_interval]))'')
          (query "out" ''-8 * sum(rate(ifHCOutOctets{ifName=~"1/1/.*"}[$__rate_interval]))'')
        ]))
        (more "Server hardware" "hardware" (idracTemperatures // { title = "iDRAC temperatures"; }))
        (more "Server hardware" "hardware" (graph "Server power" "watt" [ (query "{{instance}}" serverPower) ]))
      ])
    ];
  };

  hosts = p.dashboard {
    uid = "hosts";
    title = "Hosts";
    description = "All servers and VMs side by side";
    rows = [
      (row 11 [ hostTable ])
      (row 8 [
        (open toHost (graph "CPU" "percent" [ (query "{{instance}}" "100 - 100 * avg by (instance) (${idle})") ]))
        (open toHost (graph "Memory" "percent" [
          (query "{{instance}}" "100 - 100 * node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes")
        ]))
      ])
      (row 8 [
        (open toHost (graph "Hottest sensor" "celsius" [
          (query "{{instance}}" "max by (instance) (node_hwmon_temp_celsius)")
        ]))
        (open toHost (graph "Load per CPU" "short" [
          (query "{{instance}}" ''node_load5 / on (instance, job) count by (instance, job) (node_cpu_seconds_total{mode="idle"})'')
        ]))
      ])
      (row 8 [
        (open toHost (graph "Network" "bps" [
          (query "{{instance}} in" "8 * sum by (instance) (rate(node_network_receive_bytes_total{${realPorts}}[$__rate_interval]))")
          (query "{{instance}} out" "-8 * sum by (instance) (rate(node_network_transmit_bytes_total{${realPorts}}[$__rate_interval]))")
        ]))
        (open toHost (graph "Waiting for disks" "percentunit" [
          (query "{{instance}}" "rate(node_pressure_io_waiting_seconds_total[$__rate_interval])")
        ]))
      ])
      (row 14 [ (open toHost (p.full "Disks" "percent" [ (query "{{instance}} {{device}}" "sort_desc(${diskUse ""})") ])) ])
    ];
  };

  only = ''instance="$instance"'';
  host = p.dashboard {
    uid = "host";
    title = "Host";
    description = "One server or VM";
    menus = [ (p.menu "instance" "Host" ''label_values(up{job="node"}, instance)'') ];
    rows = [
      (row 4 [
        (upOrDown "Status" [ (query "{{instance}}" ''up{job="node", ${only}}'') ])
        (number { } "Up for" "s" [ (query "" "time() - node_boot_time_seconds{${only}}") ])
        (number (p.limits 70 90) "CPU" "percent" [ (query "" "100 - 100 * avg(rate(node_cpu_seconds_total{mode=\"idle\", ${only}}[$__rate_interval]))") ])
        (number (p.limits 80 90) "Memory" "percent" [
          (query "" "100 - 100 * node_memory_MemAvailable_bytes{${only}} / node_memory_MemTotal_bytes{${only}}")
        ])
        (number (p.limits 75 85) "Hottest" "celsius" [ (query "" "max(node_hwmon_temp_celsius{${only}})") ])
        (number (p.limits 1 1) "Failed units" "none" [ (query "" ''sum(node_systemd_unit_state{state="failed", ${only}})'') ])
      ])
      (row 8 [
        (graphWith {
          fieldConfig.defaults = {
            min = 0;
            custom.stacking.mode = "normal";
          };
        } "CPU" "percent" [
          (query "{{mode}}" ''
            100 * sum by (mode) (rate(node_cpu_seconds_total{mode!="idle", ${only}}[$__rate_interval]))
              / scalar(count(node_cpu_seconds_total{mode="idle", ${only}}))
          '')
        ])
        (graph "Memory" "bytes" [
          (query "Used" "node_memory_MemTotal_bytes{${only}} - node_memory_MemAvailable_bytes{${only}}")
          (query "Total" "node_memory_MemTotal_bytes{${only}}")
          (query "Swap used" "node_memory_SwapTotal_bytes{${only}} - node_memory_SwapFree_bytes{${only}}")
        ])
      ])
      (row 8 [
        (graph "Load" "short" [
          (query "1 minute" "node_load1{${only}}")
          (query "5 minutes" "node_load5{${only}}")
          (query "15 minutes" "node_load15{${only}}")
        ])
        (graph "Time spent waiting" "percentunit" [
          (query "for CPU" "rate(node_pressure_cpu_waiting_seconds_total{${only}}[$__rate_interval])")
          (query "for disks" "rate(node_pressure_io_waiting_seconds_total{${only}}[$__rate_interval])")
          (query "for memory" "rate(node_pressure_memory_waiting_seconds_total{${only}}[$__rate_interval])")
        ])
      ])
      (row 8 [
        (graph "Disk traffic" "Bps" [
          (query "{{device}} read" "rate(node_disk_read_bytes_total{${only}}[$__rate_interval]) > 0")
          (query "{{device}} write" "-rate(node_disk_written_bytes_total{${only}}[$__rate_interval]) < 0")
        ])
        (graph "Network" "bps" [
          (query "{{device}} in" "8 * rate(node_network_receive_bytes_total{${realPorts}, ${only}}[$__rate_interval])")
          (query "{{device}} out" "-8 * rate(node_network_transmit_bytes_total{${realPorts}, ${only}}[$__rate_interval])")
        ])
      ])
      (row 8 [
        (p.full "Disks" "percent" [ (query "{{device}}" "sort_desc(${diskUse ", ${only}"})") ])
        (states {
          "0" = state "Stopped" "text";
          "1" = state "Failed" "red";
        } "Failed units by name" [ (query "{{name}}" ''node_systemd_unit_state{state="failed", ${only}} == 1'') ])
      ])
      (section "Only on real hardware")
      (row 9 [
        (graph "Temperatures" "celsius" [
          (query "{{chip_name}} {{label}}" ''
            node_hwmon_temp_celsius{${only}}
              * on (instance, chip) group_left (chip_name) max by (instance, chip, chip_name) (node_hwmon_chip_names)
              * on (instance, chip, sensor) group_left (label) max by (instance, chip, sensor, label) (node_hwmon_sensor_label)
          '')
        ])
        (graph "Fans" "rotrpm" [ (query "{{chip}} {{sensor}}" "node_hwmon_fan_rpm{${only}}") ])
      ])
      (row 5 [
        (states {
          "1" = state "Online" "green";
          "2" = state "Degraded" "red";
        } "ZFS pools" [
          (query "{{zpool}}" ''
            2 - max by (zpool) (node_zfs_zpool_state{state="online", ${only}})
          '')
        ])
        (number (p.limits 1 10) "Memory errors" "none" [
          (query "corrected" "sum(node_edac_correctable_errors_total{${only}})")
          (query "not corrected" "sum(node_edac_uncorrectable_errors_total{${only}})")
        ])
        (number { } "Battery" "percent" [ (query "{{power_supply}}" "node_power_supply_capacity{${only}}") ])
      ])
    ];
  };

  proxmox = p.dashboard {
    uid = "proxmox";
    title = "Proxmox";
    description = "The cluster, its VMs and storage";
    rows = [
      (row 4 [
        (states {
          "0" = state "Not enough nodes" "red";
          "1" = state "OK" "green";
        } "Quorum" [ (query "Cluster" ''max(pve_cluster_info{quorate="1"}) or vector(0)'') ])
        (upOrDown "Nodes" [ (query "{{node}}" (node ''pve_up{id=~"node/.*"}'')) ])
        (number { } "VMs running" "none" [ (query "" ''count(max by (id) (pve_up{id=~"(qemu|lxc)/.*"}) == 1)'') ])
        (number (p.limits 1 100) "VMs in no backup job" "none" [ (query "" "max(pve_not_backed_up_total)") ])
      ])
      (row 11 [
        (table {
          title = "VMs and containers";
          key = "name";
          keyTitle = "VM";
          link = to "Open this VM" "guest" "var-guest=\${__value.raw}&";
          columns = [
            (columnWith (mapped {
              "0" = state "Stopped" "text";
              "1" = state "Running" "green";
            }) "Status" "none" (byGuest (guest ''pve_up{id=~"(qemu|lxc)/.*"}'')))
            (columnWith (colored 70 90) "CPU" "percent" (byGuest "100 * ${guest "pve_cpu_usage_ratio"}"))
            (column "Cores" "none" (byGuest (guest "pve_cpu_usage_limit")))
            (columnWith (colored 85 95) "Memory" "percent" (
              byGuest "100 * (max by (id) (pve_memory_usage_bytes) / max by (id) (pve_memory_size_bytes)) * on (id) group_left (name) ${guests}"
            ))
            (column "Memory size" "bytes" (byGuest (guest "pve_memory_size_bytes")))
            (column "Disk size" "bytes" (byGuest (guest "pve_disk_size_bytes")))
            (columnWith (mapped {
              "0" = state "No" "text";
              "1" = state "Yes" "green";
            }) "Starts at boot" "none" (byGuest (guest "pve_onboot_status")))
            (column "Up for" "s" (byGuest (guest "pve_uptime_seconds > 0")))
          ];
        })
      ])
      (row 8 [
        (graph "Node CPU" "percentunit" [ (query "{{node}}" (node ''pve_cpu_usage_ratio{id=~"node/.*"}'')) ])
        (graph "Node memory" "percentunit" [
          (query "{{node}}" (node ''pve_memory_usage_bytes{id=~"node/.*"} / pve_memory_size_bytes''))
        ])
      ])
      (row 8 [
        (open toGuest (graph "VM CPU" "percentunit" [
          (query "{{name}}" (guest ''pve_cpu_usage_ratio{id=~"(qemu|lxc)/.*"}''))
        ]))
        (open toGuest (graph "VM memory" "bytes" [
          (query "{{name}}" (guest ''pve_memory_usage_bytes{id=~"(qemu|lxc)/.*"}''))
        ]))
      ])
      (row 8 [
        (open toGuest (graph "VM network" "bps" [
          (query "{{name}} in" "8 * ${guest "rate(pve_network_receive_bytes_total[$__rate_interval])"}")
          (query "{{name}} out" "-8 * ${guest "rate(pve_network_transmit_bytes_total[$__rate_interval])"}")
        ]))
        (open toGuest (graph "VM disk traffic" "Bps" [
          (query "{{name}} read" (guest "rate(pve_disk_read_bytes_total[$__rate_interval])"))
          (query "{{name}} write" "-1 * ${guest "rate(pve_disk_written_bytes_total[$__rate_interval])"}")
        ]))
      ])
      (row 9 [ (p.full "Storage" "percent" [ (query "{{storage}}" "sort_desc(${storage})") ]) ])
    ];
  };

  guestPage = p.dashboard {
    uid = "guest";
    title = "VM";
    description = "One VM or container, as Proxmox sees it";
    menus = [ (p.menu "guest" "VM" ''label_values(pve_guest_info{template="0"}, name)'') ];
    rows = [
      (row 4 [
        (wide 8 (states {
          "0" = state "Stopped" "red";
          "1" = state "Running" "green";
        } "Status" [ (query "$guest" (thisGuest "pve_up")) ]))
        (number { } "Up for" "s" [ (query "" (thisGuest "pve_uptime_seconds")) ])
        (number (p.limits 70 90) "CPU" "percent" [ (query "" "100 * ${thisGuest "pve_cpu_usage_ratio"}") ])
        (number { } "Cores" "none" [ (query "" (thisGuest "pve_cpu_usage_limit")) ])
        (number { } "Disk size" "bytes" [ (query "" (thisGuest "pve_disk_size_bytes")) ])
      ])
      (row 9 [
        (graph "CPU" "percentunit" [ (query "$guest" (thisGuest "pve_cpu_usage_ratio")) ])
        (graph "Memory" "bytes" [
          (query "Used" (thisGuest "pve_memory_usage_bytes"))
          (query "Total" (thisGuest "pve_memory_size_bytes"))
        ])
      ])
      (row 9 [
        (graph "Network" "bps" [
          (query "in" "8 * ${thisGuest "rate(pve_network_receive_bytes_total[$__rate_interval])"}")
          (query "out" "-8 * ${thisGuest "rate(pve_network_transmit_bytes_total[$__rate_interval])"}")
        ])
        (graph "Disk traffic" "Bps" [
          (query "read" (thisGuest "rate(pve_disk_read_bytes_total[$__rate_interval])"))
          (query "write" "-1 * ${thisGuest "rate(pve_disk_written_bytes_total[$__rate_interval])"}")
        ])
      ])
    ];
  };

  ports = ''ifName=~"1/1/.*"'';
  chosen = ''ifName=~"$port"'';
  # The switch numbers PoE ports by slot and port, not by the name if_mib uses
  poePort = metric: ''max by (ifName) (label_replace(${metric}, "ifName", "1/1/$1", "port", "(.*)"))'';
  switch = p.dashboard {
    uid = "switch";
    title = "Switch";
    description = "Ports, PoE and hardware";
    menus = [ (p.menuWithAll "port" "Port" "1/1/.*" "label_values(ifOperStatus{${ports}}, ifName)") ];
    rows = [
      (row 4 [
        (number { } "Ports up" "none" [ (query "" "count(ifOperStatus{${ports}} == 1)") ])
        (number { } "Up for" "s" [ (query "" "max(sysUpTime) / 100") ])
        (number (p.limits 70 90) "CPU" "percent" [ (query "" "max(omniswitch_cpu_percent)") ])
        (number (p.limits 80 90) "Memory" "percent" [ (query "" "max(omniswitch_memory_percent)") ])
        (number (p.limits 65 75) "Temperature" "celsius" [ (query "" "max(omniswitch_board_celsius)") ])
        (number { } "PoE used" "watt" [ (query "" "sum(omniswitch_poe_port_power) / 1000") ])
      ])
      (row 8 [
        (graph "Traffic" "bps" [
          (query "{{ifName}} in" "8 * rate(ifHCInOctets{${chosen}}[$__rate_interval]) > 0")
          (query "{{ifName}} out" "-8 * rate(ifHCOutOctets{${chosen}}[$__rate_interval]) < 0")
        ])
        (graph "Errors and drops" "pps" [
          (query "All errors" "sum(rate(ifInErrors{${chosen}}[$__rate_interval]) + rate(ifOutErrors{${chosen}}[$__rate_interval]))")
          (query "All drops" "sum(rate(ifInDiscards{${chosen}}[$__rate_interval]) + rate(ifOutDiscards{${chosen}}[$__rate_interval]))")
          (query "{{ifName}} errors in" "rate(ifInErrors{${chosen}}[$__rate_interval]) > 0")
          (query "{{ifName}} errors out" "rate(ifOutErrors{${chosen}}[$__rate_interval]) > 0")
          (query "{{ifName}} dropped in" "rate(ifInDiscards{${chosen}}[$__rate_interval]) > 0")
          (query "{{ifName}} dropped out" "rate(ifOutDiscards{${chosen}}[$__rate_interval]) > 0")
        ])
      ])
      (row 16 [
        (table {
          title = "Ports";
          key = "ifName";
          keyTitle = "Port";
          link = to "Graph only this port" "switch" "var-port=\${__value.raw}&";
          sortBy = "Status";
          columns = [
            (columnWith (mapped {
              "1" = state "Up" "green";
              "2" = state "Down" "text";
            }) "Status" "none" "max by (ifName) (ifOperStatus{${ports}})")
            (column "Speed" "bps" "max by (ifName) (ifHighSpeed{${ports}} > 0) * 1000000")
            (column "In" "bps" "8 * max by (ifName) (rate(ifHCInOctets{${ports}}[$__rate_interval]))")
            (column "Out" "bps" "8 * max by (ifName) (rate(ifHCOutOctets{${ports}}[$__rate_interval]))")
            (columnWith (colored 1 100) "Errors, last day" "none" ''
              max by (ifName) (increase(ifInErrors{${ports}}[1d]) + increase(ifOutErrors{${ports}}[1d]))
            '')
            (columnWith (mapped {
              "1" = state "On" "green";
              "2" = state "Off" "text";
              "3" = state "Searching" "text";
              "4" = state "Fault" "red";
              "6" = state "Denied" "orange";
            }) "PoE" "none" (poePort "omniswitch_poe_port_status"))
            (column "PoE power" "mwatt" (poePort "omniswitch_poe_port_power"))
          ];
        })
      ])
      (row 8 [
        (graph "PoE" "watt" [
          (query "Used" "sum(omniswitch_poe_port_power) / 1000")
          (query "Limit" "sum(omniswitch_poe_max_watts)")
        ])
        (graph "Temperature" "celsius" [ (query "{{part}}" "omniswitch_board_celsius > 0") ])
        (graph "CPU and memory" "percent" [
          (query "CPU" "max(omniswitch_cpu_percent)")
          (query "Memory" "max(omniswitch_memory_percent)")
        ])
      ])
      (row 5 [
        (states {
          "1" = state "Up" "green";
          "2" = state "Down" "red";
          "6" = state "Not there" "text";
          "7" = state "No power" "red";
        } "Parts" [ (query "{{part}}" "omniswitch_part_status") ])
        (states {
          "0" = state "Unknown" "text";
          "1" = state "Stopped" "red";
          "2" = state "Running" "green";
        } "Fans" [ (query "Fan {{fan}}" "omniswitch_fan_status") ])
      ])
    ];
  };

  hardware = p.dashboard {
    uid = "hardware";
    title = "Server hardware";
    description = "What the iDRAC reports, even while the server is off";
    rows = [
      (row 4 [
        (wide 12 (health "Parts" [
          (query "{{part}}" ''
            max by (instance, part) (
              label_replace(
                {__name__=~"systemState.*StatusCombined|globalStorageStatus"},
                "part", "$1", "__name__", "(?:systemState|global)(.*?)(?:Device)?Status(?:Combined)?"
              )
            )
          '')
        ]))
        (number { } "Power" "watt" [ (query "" "sum(${serverPower})") ])
        (number { } "Energy, last day" "kwatth" [ (query "" "24 * sum(avg_over_time((${serverPower})[1d:5m])) / 1000") ])
      ])
      (row 9 [
        idracTemperatures
        (graph "Fans" "rotrpm" [ (query "{{coolingDeviceLocationName}}" (named "coolingDevice" "coolingDeviceReading")) ])
      ])
      (row 8 [
        (graph "Power" "watt" [ (query "{{instance}}" serverPower) ])
        (graph "Power supply current" "amp" [
          # tenths of an amp
          (query "{{amperageProbeLocationName}}" ''
            amperageProbeReading / 10
              * on (instance, amperageProbechassisIndex, amperageProbeIndex)
                group_left (amperageProbeLocationName) amperageProbeLocationName{amperageProbeLocationName=~".*Current.*"}
          '')
        ])
      ])
      (row 5 [
        (health "Temperature sensors" [ (query "{{temperatureProbeLocationName}}" (named "temperatureProbe" "temperatureProbeStatus")) ])
        (health "Fan health" [ (query "{{coolingDeviceLocationName}}" (named "coolingDevice" "coolingDeviceStatus")) ])
      ])
    ];
  };

  # NUT gives the load as a percentage of what the UPS can supply
  upsPower = "network_ups_tools_ups_load / 100 * network_ups_tools_ups_realpower_nominal";
  # For numbers that are bad when low
  atLeast =
    bad: warn:
    p.steps [
      (p.step "red" null)
      (p.step "orange" bad)
      (p.step "green" warn)
    ];
  ups = p.dashboard {
    uid = "ups";
    title = "UPS";
    description = "Battery, load and mains power";
    rows = [
      (row 4 [
        (states {
          "0" = state "On mains" "green";
          "1" = state "On battery" "red";
        } "Power" [ (query "{{instance}}" ''network_ups_tools_ups_status{flag="OB"}'') ])
        (states {
          "0" = state "OK" "green";
          "1" = state "Replace" "red";
        } "Battery health" [ (query "{{instance}}" ''network_ups_tools_ups_status{flag="RB"}'') ])
        (number (atLeast 50 90) "Charge" "percent" [ (query "{{instance}}" "network_ups_tools_battery_charge") ])
        (number (atLeast 180 300) "Would last" "s" [ (query "{{instance}}" "network_ups_tools_battery_runtime") ])
        (number (p.limits 80 90) "Load" "percent" [ (query "{{instance}}" "network_ups_tools_ups_load") ])
        (number { } "Power used" "watt" [ (query "{{instance}}" upsPower) ])
      ])
      (row 8 [
        (graph "Power used" "watt" [
          (query "{{instance}}" upsPower)
          (query "{{instance}} limit" "network_ups_tools_ups_realpower_nominal")
        ])
        (graph "Would last" "s" [
          (query "{{instance}}" "network_ups_tools_battery_runtime")
          (query "{{instance}} low battery" "network_ups_tools_battery_runtime_low")
        ])
      ])
      (row 8 [
        (graph "Mains voltage" "volt" [
          (query "{{instance}}" "network_ups_tools_input_voltage")
          (query "{{instance}} goes to battery below" "network_ups_tools_input_transfer_low")
          (query "{{instance}} goes to battery above" "network_ups_tools_input_transfer_high")
        ])
        (graph "Charge" "percent" [ (query "{{instance}}" "network_ups_tools_battery_charge") ])
        (graph "Battery voltage" "volt" [ (query "{{instance}}" "network_ups_tools_battery_voltage") ])
      ])
    ];
  };

  collection = p.dashboard {
    uid = "collection";
    title = "Monitoring";
    description = "Which services answer, and whether the monitoring itself works";
    rows = [
      (row 6 [ (upOrDown "Services" [ (query "{{instance}}" services) ]) ])
      (row 7 [
        (graph "Time for a service to answer" "s" [ (query "{{instance}}" ''max by (instance) (probe_duration_seconds{job="service"})'') ])
      ])
      (row 9 [ (upOrDown "Everything collected" [ (query "{{instance}} ({{job}})" allUp) ]) ])
      (row 9 [
        (graph "Time to collect" "s" [ (query "{{instance}} ({{job}})" "max by (instance, job) (scrape_duration_seconds)") ])
        (graph "Metrics collected" "short" [
          (query "{{instance}} ({{job}})" "sum by (instance, job) (scrape_samples_post_metric_relabeling)")
        ])
      ])
    ];
  };
in
[
  overview
  hosts
  host
  proxmox
  guestPage
  switch
  hardware
  ups
  collection
]
