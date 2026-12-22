# An snmp_exporter module for Alcatel-Lucent OmniSwitches on AOS 8 (sw1 is an
# OS6860-P48): temperature, fans, power supplies, PoE, CPU and memory. Ports come
# from the exporter's own if_mib module.
#
# Numbers are from ALCATEL-IND1-CHASSIS-MIB, -INLINE-POWER-MIB and -HEALTH-MIB.
# Whatever the switch doesn't have is just missing, not an error.
let
  base = "1.3.6.1.4.1.6486.801.1";
  chassis = "${base}.1.1.3.1.1";
  physical = "${base}.1.1.1.1.1.1";
  poe = "${base}.2.1.27.1.1";
  health = "${base}.2.1.16.1.1.1.1.1";

  index = labelname: { inherit labelname; type = "gauge"; };
  # What the switch calls the part, from the standard ENTITY-MIB
  part = {
    indexes = [ (index "entPhysicalIndex") ];
    lookups = [
      {
        labels = [ "entPhysicalIndex" ];
        labelname = "part";
        oid = "1.3.6.1.2.1.47.1.1.1.1.7";
        type = "DisplayString";
      }
    ];
  };
  fan = part // { indexes = part.indexes ++ [ (index "fan") ]; };
  port = { indexes = [ (index "slot") (index "port") ]; };
  slot = { indexes = [ (index "slot") ]; };

  gauge = name: oid: help: extra: {
    inherit name oid help;
    type = "gauge";
  } // extra;

  tables = [
    (gauge "omniswitch_board_celsius" "${chassis}.3.1.8" "Board temperature" part)
    (gauge "omniswitch_temperature_status" "${chassis}.3.1.4" "3 is normal, 4 over the warning threshold, 5 over the danger one" part)
    (gauge "omniswitch_fan_status" "${chassis}.11.1.2" "0 no status, 1 not running, 2 running" fan)
    (gauge "omniswitch_fan_rpm" "${chassis}.11.1.4" "Fan speed" fan)
    (gauge "omniswitch_part_status" "${physical}.2" "1 up, 2 down, 6 not present, 7 unpowered; others are normal states" part)
    (gauge "omniswitch_supply_watts" "${physical}.34" "Power drawn through a power supply" part)
    (gauge "omniswitch_poe_port_power" "${poe}.1.1.2" "PoE power used by a port, as the switch reports it (probably milliwatts)" port)
    (gauge "omniswitch_poe_port_status" "${poe}.1.1.3" "1 on, 2 off, 3 searching, 4 fault, 6 denied" port)
    (gauge "omniswitch_cpu_percent" "${health}.11" "CPU, one-minute average" slot)
    (gauge "omniswitch_memory_percent" "${health}.8" "Memory, one-minute average" slot)
  ];
  scalars = [
    (gauge "omniswitch_poe_max_watts" "${poe}.9.1" "Most power PoE may use" { })
    (gauge "omniswitch_poe_used_watts" "${poe}.9.2" "Power PoE is using" { })
  ];
in
{
  walk = map (m: m.oid) tables ++ [ "1.3.6.1.2.1.47.1.1.1.1.7" ];
  get = map (m: "${m.oid}.0") scalars;
  metrics = tables ++ scalars;
}
