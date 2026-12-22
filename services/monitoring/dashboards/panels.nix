# What the dashboards in ./default.nix are made of
{ lib, datasource }:
let
  source = {
    type = "prometheus";
    uid = datasource;
  };
  merge = lib.foldl' lib.recursiveUpdate { };
in
rec {
  inherit merge;

  # In a graph, and in anything showing one value per series
  query = legendFormat: expr: { inherit legendFormat expr; };

  panel =
    type: title: unit: queries: extra:
    merge [
      {
        inherit type title;
        datasource = source;
        targets = lib.imap0 (i: q: {
          refId = "Q${toString i}";
          datasource = source;
          inherit (q) expr legendFormat;
          instant = type != "timeseries";
          range = type == "timeseries";
        }) queries;
        fieldConfig = {
          defaults = { inherit unit; };
          overrides = [ ];
        };
      }
      extra
    ];

  step = color: value: { inherit color value; };
  steps = values: {
    fieldConfig.defaults = {
      color.mode = "thresholds";
      thresholds = {
        mode = "absolute";
        steps = values;
      };
    };
  };
  # Green, then orange and red from these values
  limits =
    warn: bad:
    steps [
      (step "green" null)
      (step "orange" warn)
      (step "red" bad)
    ];
  percent = {
    fieldConfig.defaults = {
      min = 0;
      max = 100;
    };
  };

  graphWith = extra: title: unit: queries: panel "timeseries" title unit queries (merge [
    {
      fieldConfig.defaults.custom = {
        fillOpacity = 10;
        showPoints = "never";
      };
      options.tooltip = {
        mode = "multi";
        sort = "desc";
      };
    }
    extra
  ]);
  graph = graphWith { };

  bars =
    extra: title: unit: queries:
    panel "bargauge" title unit queries (merge [
      {
        options = {
          orientation = "horizontal";
          displayMode = "basic";
        };
      }
      extra
    ]);
  full = bars (merge [
    percent
    (limits 80 90)
  ]);

  # One big number per series
  number =
    extra: title: unit: queries:
    panel "stat" title unit queries (merge [
      # Otherwise Grafana turns anything above 80 red
      (steps [ (step "text" null) ])
      {
        options = {
          graphMode = "none";
          colorMode = "value";
        };
      }
      extra
    ]);

  # Colored tiles, for numbers that stand for a state: { "3" = { text, color }; }
  states =
    values: title: queries:
    panel "stat" title "none" queries {
      fieldConfig.defaults = {
        color.mode = "thresholds";
        thresholds = {
          mode = "absolute";
          steps = [ (step "transparent" null) ];
        };
        noValue = "None";
        mappings = [
          {
            type = "value";
            options = values;
          }
        ];
      };
      options = {
        colorMode = "background";
        graphMode = "none";
        textMode = "value_and_name";
      };
    };
  state = text: color: { inherit text color; };
  upOrDown = states {
    "0" = state "Down" "red";
    "1" = state "Up" "green";
  };
  # As Dell's SNMP reports it
  health = states {
    "1" = state "Other" "text";
    "2" = state "Unknown" "text";
    "3" = state "OK" "green";
    "4" = state "Warning" "orange";
    "5" = state "Critical" "red";
    "6" = state "Failed" "red";
  };

  # A row per value of the label `key`. Each query has to come down to just that label.
  column = name: unit: expr: {
    inherit name unit expr;
    extra = [ ];
  };
  columnWith = extra: name: unit: expr: column name unit expr // { inherit extra; };
  colored = warn: bad: [
    {
      id = "thresholds";
      value = (limits warn bad).fieldConfig.defaults.thresholds;
    }
    {
      id = "custom.cellOptions";
      value.type = "color-text";
    }
  ];
  mapped = values: [
    {
      id = "mappings";
      value = [
        {
          type = "value";
          options = values;
        }
      ];
    }
    {
      id = "custom.cellOptions";
      value.type = "color-text";
    }
  ];
  table =
    {
      title,
      key,
      keyTitle,
      link ? null,
      columns,
      sortBy ? keyTitle,
      desc ? false,
    }:
    {
      type = "table";
      inherit title;
      datasource = source;
      targets = lib.imap0 (i: c: {
        refId = "Q${toString i}";
        datasource = source;
        inherit (c) expr;
        format = "table";
        instant = true;
        range = false;
      }) columns;
      transformations = [
        {
          id = "merge";
          options = { };
        }
        {
          id = "organize";
          options = {
            excludeByName.Time = true;
            indexByName = {
              ${key} = 0;
            }
            // lib.listToAttrs (lib.imap0 (i: _: lib.nameValuePair "Value #Q${toString i}" (i + 1)) columns);
            renameByName = {
              ${key} = keyTitle;
            }
            // lib.listToAttrs (lib.imap0 (i: c: lib.nameValuePair "Value #Q${toString i}" c.name) columns);
          };
        }
      ];
      options = {
        cellHeight = "sm";
        sortBy = [
          {
            displayName = sortBy;
            inherit desc;
          }
        ];
      };
      fieldConfig = {
        defaults = { };
        overrides =
          map (c: {
            matcher = {
              id = "byName";
              options = c.name;
            };
            properties = [
              {
                id = "unit";
                value = c.unit;
              }
            ]
            ++ lib.optional (c.unit != "none") {
              id = "decimals";
              value = 1;
            }
            ++ c.extra;
          }) columns
          ++ lib.optional (link != null) {
            matcher = {
              id = "byName";
              options = keyTitle;
            };
            properties = [
              {
                id = "links";
                value = [ link ];
              }
            ];
          };
      };
    };

  # Links keep the time range. `open` is for clicking on a value, `more` puts a link
  # in the corner of a panel.
  to = title: uid: vars: {
    inherit title;
    url = "/d/${uid}?${vars}\${__url_time_range}";
  };
  open = link: panel: merge [
    panel
    { fieldConfig.defaults.links = [ link ]; }
  ];
  more = title: uid: panel: panel // { links = [ (to title uid "") ]; };

  # Panels in a row share its width evenly, apart from ones with a width (of 24)
  wide = width: panel: panel // { inherit width; };
  row = height: panels: { inherit height panels; };
  section = title: {
    height = 1;
    panels = [
      {
        type = "row";
        inherit title;
        collapsed = false;
        panels = [ ];
      }
    ];
  };

  # A menu at the top, filled in from a label's values
  menu = name: label: values: {
    type = "query";
    inherit name label;
    datasource = source;
    definition = values;
    query = {
      query = values;
      refId = "menu";
    };
    refresh = 2;
    sort = 1;
    includeAll = false;
    multi = false;
  };
  menuWithAll = name: label: all: values: menu name label values // {
    includeAll = true;
    multi = true;
    allValue = all;
    current = {
      text = [ "All" ];
      value = [ "$__all" ];
    };
  };

  dashboard =
    {
      uid,
      title,
      description,
      rows,
      menus ? [ ],
    }:
    let
      place =
        { y, panels }:
        r:
        let
          fixed = lib.filter (p: p ? width) r.panels;
          taken = lib.foldl' (n: p: n + p.width) 0 fixed;
          share = (24 - taken) / (lib.max 1 (lib.length r.panels - lib.length fixed));
          placed = lib.foldl' (
            acc: p:
            let
              w = p.width or share;
            in
            {
              x = acc.x + w;
              panels = acc.panels ++ [
                (
                  removeAttrs p [ "width" ]
                  // {
                    gridPos = {
                      inherit (acc) x;
                      inherit y w;
                      h = r.height;
                    };
                  }
                )
              ];
            }
          ) { x = 0; panels = [ ]; } r.panels;
        in
        {
          y = y + r.height;
          panels = panels ++ placed.panels;
        };
    in
    {
      inherit uid title description;
      # What the links along the top of every dashboard go by
      tags = [ "sussynet" ];
      links = [
        {
          type = "dashboards";
          title = "";
          tags = [ "sussynet" ];
          asDropdown = false;
          includeVars = false;
          keepTime = true;
          targetBlank = false;
        }
      ];
      editable = false;
      schemaVersion = 39;
      refresh = "30s";
      time = {
        from = "now-6h";
        to = "now";
      };
      templating.list = menus;
      panels = lib.imap1 (id: p: p // { inherit id; }) (lib.foldl' place { y = 0; panels = [ ]; } rows).panels;
    };
}
