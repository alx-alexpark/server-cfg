# An snmp_exporter module for iDRACs, tried on an iDRAC7 (R720). The exporter's own
# dell module reads everything there is, which takes this one over 50 seconds, so
# this is only what's worth watching. Names and numbers are the same, from
# IDRAC-MIB-SMIv2.
let
  base = "1.3.6.1.4.1.674.10892.5";

  indexed = map (labelname: { inherit labelname; type = "gauge"; });
  metric = type: indexes: name: oid: help: {
    inherit name type help;
    oid = "${base}.${oid}";
    indexes = indexed indexes;
  };

  probe = [ "temperatureProbechassisIndex" "temperatureProbeIndex" ];
  fan = [ "coolingDevicechassisIndex" "coolingDeviceIndex" ];
  power = [ "amperageProbechassisIndex" "amperageProbeIndex" ];
  supply = [ "powerSupplychassisIndex" "powerSupplyIndex" ];
  disk = [ "physicalDiskNumber" ];
  volume = [ "virtualDiskNumber" ];

  # The worst status among all the parts of one kind
  part = kind: column:
    metric "gauge" [ "systemStatechassisIndex" ] "systemState${kind}StatusCombined"
      "4.200.10.1.${toString column}" "3 is ok; 4 and up are warnings to failures";

  tables = [
    (metric "gauge" probe "temperatureProbeStatus" "4.700.20.1.5" "3 is ok")
    (metric "gauge" probe "temperatureProbeReading" "4.700.20.1.6" "Tenths of a degree Celsius")
    (metric "DisplayString" probe "temperatureProbeLocationName" "4.700.20.1.8" "Where the probe is")
    (metric "gauge" fan "coolingDeviceStatus" "4.700.12.1.5" "3 is ok")
    (metric "gauge" fan "coolingDeviceReading" "4.700.12.1.6" "Fan speed, RPM")
    (metric "DisplayString" fan "coolingDeviceLocationName" "4.700.12.1.8" "Which fan")
    (metric "gauge" power "amperageProbeReading" "4.600.30.1.6" "Tenths of an amp, or watts for the system's power use")
    (metric "DisplayString" power "amperageProbeLocationName" "4.600.30.1.8" "What the probe measures")
    (metric "gauge" supply "powerSupplyStatus" "4.600.12.1.5" "3 is ok")
    (metric "gauge" disk "physicalDiskState" "5.1.20.130.4.1.4" "3 online, 5 offline, 7 failed, 8 non-RAID")
    (metric "gauge" disk "physicalDiskComponentStatus" "5.1.20.130.4.1.24" "3 is ok")
    (metric "gauge" disk "physicalDiskSmartAlertIndication" "5.1.20.130.4.1.31" "1 when the disk predicts its own failure")
    (metric "DisplayString" disk "physicalDiskName" "5.1.20.130.4.1.2" "Which disk")
    (metric "gauge" volume "virtualDiskState" "5.1.20.140.1.1.4" "2 online, 3 failed, 4 degraded")
  ];
  # A server has one chassis, so these are fetched directly: walking each is slow
  parts = [
    (part "PowerSupply" 9)
    (part "Voltage" 12)
    (part "Amperage" 15)
    (part "CoolingDevice" 21)
    (part "Temperature" 24)
    (part "MemoryDevice" 27)
    (part "ChassisIntrusion" 30)
    (part "ProcessorDevice" 50)
    (part "Battery" 52)
  ];
  # Not globalSystemStatus or the chassis status: AmogusServer's are always critical,
  # because the unused BP2 backplane has no cables
  scalars = [
    (metric "gauge" [ ] "globalStorageStatus" "2.3" "3 is ok; 4 and up are warnings to failures")
  ];
in
{
  walk = map (m: m.oid) tables;
  get = map (m: "${m.oid}.0") scalars ++ map (m: "${m.oid}.1") parts;
  metrics = tables ++ parts ++ scalars;
}
