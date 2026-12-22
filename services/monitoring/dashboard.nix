# Grafana's "Overview" dashboard
{ lib, datasource }:
let
  source = {
    type = "prometheus";
    uid = datasource;
  };

  panel =
    type: title: unit: queries: extra:
    lib.recursiveUpdate {
      inherit type title;
      datasource = source;
      targets = lib.imap0 (i: query: {
        refId = "Q${toString i}";
        datasource = source;
        inherit (query) expr legendFormat;
        instant = type != "timeseries";
        range = type == "timeseries";
      }) queries;
      fieldConfig = {
        defaults = { inherit unit; };
        overrides = [ ];
      };
    } extra;
  query = legendFormat: expr: { inherit legendFormat expr; };
  graph = title: unit: queries: panel "timeseries" title unit queries {
    fieldConfig.defaults.custom = {
      fillOpacity = 10;
      showPoints = "never";
    };
    options.tooltip.mode = "multi";
  };
  percent = {
    fieldConfig.defaults = {
      min = 0;
      max = 100;
    };
  };
  steps = values: {
    fieldConfig.defaults = {
      color.mode = "thresholds";
      thresholds = {
        mode = "absolute";
        steps = values;
      };
    };
  };
  step = color: value: { inherit color value; };

  upOrDown =
    title: queries:
    panel "stat" title "none" queries (
      lib.recursiveUpdate
        (steps [
          (step "red" null)
          (step "green" 1)
        ])
        {
          fieldConfig.defaults.mappings = [
            {
              type = "value";
              options = {
                "0".text = "Down";
                "1".text = "Up";
              };
            }
          ];
          options = {
            colorMode = "background";
            graphMode = "none";
            textMode = "value_and_name";
          };
        }
    );

  row = height: panels: { inherit height panels; };

  rows = [
    (row 5 [
      (upOrDown "Hosts" [ (query "{{instance}}" ''max by (instance) (up{job="node"})'') ])
      (upOrDown "Devices" [
        (query "{{instance}} ({{job}})" ''max by (instance, job) (up{job=~"proxmox|switch|idrac"})'')
      ])
    ])
    (row 6 [
      (upOrDown "VMs and containers" [
        (query "{{name}}" ''
          max by (id) (pve_up{id=~"(qemu|lxc)/.*"})
            * on (id) group_left (name) max by (id, name) (pve_guest_info)
        '')
      ])
    ])
    (row 8 [
      (graph "CPU" "percent" [
        (query "{{instance}}" ''100 - 100 * avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[$__rate_interval]))'')
      ])
      (graph "Memory" "percent" [
        (query "{{instance}}" "100 - 100 * node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes")
      ])
    ])
    (row 8 [
      (graph "Hottest sensor" "celsius" [
        (query "{{instance}}" "max by (instance) (node_hwmon_temp_celsius)")
      ])
      (graph "iDRAC temperatures" "celsius" [
        # tenths of a degree
        (query "{{instance}} {{temperatureProbeLocationName}}" ''
          temperatureProbeReading / 10
            * on (instance, temperatureProbechassisIndex, temperatureProbeIndex)
              group_left (temperatureProbeLocationName) temperatureProbeLocationName
        '')
      ])
    ])
    (row 8 [
      (panel "bargauge" "Disks" "percent" [
        (query "{{instance}} {{device}}" ''
          sort_desc(100 - 100 * min by (instance, device) (
            node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|overlay|squashfs|efivarfs"}
              / node_filesystem_size_bytes
          ))
        '')
      ] (
        lib.recursiveUpdate percent (
          lib.recursiveUpdate
            (steps [
              (step "green" null)
              (step "orange" 80)
              (step "red" 90)
            ])
            {
              options = {
                orientation = "horizontal";
                displayMode = "basic";
              };
            }
        )
      ))
      (graph "iDRAC fans" "rotrpm" [
        (query "{{instance}} {{coolingDeviceLocationName}}" ''
          coolingDeviceReading
            * on (instance, coolingDevicechassisIndex, coolingDeviceIndex)
              group_left (coolingDeviceLocationName) coolingDeviceLocationName
        '')
      ])
    ])
    (row 8 [
      (graph "Busiest VMs" "percentunit" [
        (query "{{name}}" ''
          topk(10, max by (id) (pve_cpu_usage_ratio{id=~"(qemu|lxc)/.*"})
            * on (id) group_left (name) max by (id, name) (pve_guest_info))
        '')
      ])
      (graph "Network" "bps" [
        (query "{{instance}} in" ''8 * sum by (instance) (rate(node_network_receive_bytes_total{device=~"en.*|eth.*"}[$__rate_interval]))'')
        (query "{{instance}} out" ''-8 * sum by (instance) (rate(node_network_transmit_bytes_total{device=~"en.*|eth.*"}[$__rate_interval]))'')
      ])
    ])
    (row 8 [
      (graph "Switch PoE" "watt" [
        (query "{{instance}} used" "omniswitch_poe_used_watts")
        (query "{{instance}} limit" "omniswitch_poe_max_watts")
      ])
      (graph "Switch temperature" "celsius" [
        (query "{{instance}} {{part}}" "omniswitch_board_celsius > 0")
      ])
    ])
    (row 8 [
      (graph "Switch traffic" "bps" [
        (query "{{ifName}} in" "8 * rate(ifHCInOctets[$__rate_interval]) > 0")
        (query "{{ifName}} out" "-8 * rate(ifHCOutOctets[$__rate_interval]) < 0")
      ])
      (graph "Switch errors" "pps" [
        (query "{{ifName}} in" "rate(ifInErrors[$__rate_interval]) > 0")
        (query "{{ifName}} out" "rate(ifOutErrors[$__rate_interval]) > 0")
      ])
    ])
  ];

  # Panels in a row share its width evenly
  placed = lib.foldl' (
    acc:
    { height, panels }:
    let
      w = 24 / lib.length panels;
    in
    {
      y = acc.y + height;
      panels =
        acc.panels
        ++ lib.imap0 (
          i: p:
          p
          // {
            gridPos = {
              x = i * w;
              inherit (acc) y;
              inherit w;
              h = height;
            };
          }
        ) panels;
    }
  ) { y = 0; panels = [ ]; } rows;
in
{
  uid = "overview";
  title = "Overview";
  editable = false;
  schemaVersion = 39;
  refresh = "30s";
  time = {
    from = "now-6h";
    to = "now";
  };
  panels = lib.imap1 (id: p: p // { inherit id; }) placed.panels;
}
