{
  lib,
  pkgs,
  config,
  ...
}:
with lib;
let
  cfg = config.services.sentinelone;

  # read-only parts of the agent, bind-mounted from the package over
  # /opt/sentinelone (the rest lives in the writable dataDir)
  mountPaths = [
    "bin"
    "ebpfs"
    "ranger"
  ];
  mkBindMount = path: {
    what = "${cfg.package}/opt/sentinelone/${path}";
    where = "/opt/sentinelone/${path}";
    type = "none";
    options = "bind,ro";
    requires = [
      "opt-sentinelone.mount"
      "sentinelone-init.service"
    ];
    after = [
      "opt-sentinelone.mount"
      "sentinelone-init.service"
    ];
    unitConfig = {
      DefaultDependencies = "no";
      Conflicts = "umount.target";
      Before = "umount.target";
    };
  };

  # Based on https://github.com/jiriks74/sentinelone-nix (module.nix).
  # On first start (empty dataDir) copies the writable part of the agent and
  # writes the configuration normally produced by the .deb postinst.
  initScript = pkgs.writeShellScriptBin "sentinelone-init.sh" ''
    mkdir -p ${cfg.dataDir}

    # initialize the data directory
    if [ -z "$(ls -A ${cfg.dataDir} 2>/dev/null)" ]; then
      find "${cfg.package}/opt/sentinelone/" -mindepth 1 -maxdepth 1 ! -name "bin" ! -name "ebpfs" ! -name "ranger" -exec cp -r {} "${cfg.dataDir}/" \;

      cat << EOF > ${cfg.dataDir}/configuration/installation_params.json
    {
      "PACKAGE_TYPE": "deb",
      "SERVICE_TYPE": "systemd"
    }
    EOF
      siteKey=$(cat ${cfg.sentinelOneManagementTokenPath} | base64 -d | ${getExe pkgs.jq} .site_key)
      mgmtUrl=$(cat ${cfg.sentinelOneManagementTokenPath} | base64 -d | ${getExe pkgs.jq} .url)
      cat << EOF > ${cfg.dataDir}/configuration/basic.conf
    {
        "mgmt_device-type": 1,
        "mgmt_site-key": $siteKey,
        "mgmt_url": $mgmtUrl
    }
    EOF

      # files copied from the store are read-only
      chmod -R u+w ${cfg.dataDir}

      # disable_account_login (deb postinst): shell rc files point to login.sh
      for rc in .profile .login .shrc .bashrc .zshrc .tcshrc .kshrc; do
        ln -sf login.sh ${cfg.dataDir}/home/$rc
      done
      chmod 0700 ${cfg.dataDir}/home
      chmod 0400 ${cfg.dataDir}/home/login.sh

      # set_permissions + fix_root_owner (deb postinst)
      chown -R sentinelone:sentinelone ${cfg.dataDir}
      for p in home configuration/sentineld configuration/sentinelone.service; do
        chown -R root:root ${cfg.dataDir}/$p
      done
    fi

    # The agent verifies signatures of its libraries, so keep the copies in
    # dataDir identical to the package on every start (not only on first init).
    # Files the agent creates in lib/ (libtracer_load.json) are left alone.
    for f in ${cfg.package}/opt/sentinelone/lib/*; do
      install -o sentinelone -g sentinelone -m 0600 -t ${cfg.dataDir}/lib "$f"
    done
  '';

  # sentinelctl is not patched (the agent verifies its signature and that it is
  # run from /opt/sentinelone/bin), so it runs in an FHS environment. Based on
  # sentinelone-nix commit ca62697.
  sentinelctlFhs = pkgs.buildFHSEnv {
    name = "sentinelctl";
    targetPkgs = pkgs: [ pkgs.stdenv.cc.cc.lib ];
    runScript = "/opt/sentinelone/bin/sentinelctl";
  };
  # Enters the namespaces of the running service first, as upstream does.
  sentinelctlScript = pkgs.writeShellApplication {
    name = "sentinelctl";
    runtimeInputs = [
      config.systemd.package
      pkgs.util-linux
      sentinelctlFhs
    ];
    text = ''
      if [ "$EUID" -ne 0 ]; then
        echo "$0 must be run with root privileges"
        exit 1
      fi

      exec nsenter --all \
        --target "$(systemctl show -P MainPID sentinelone)" \
        -- sentinelctl "$@"
    '';
  };
in
{
  options.services.sentinelone = {
    enable = mkEnableOption "SentinelOne Service";
    package = mkOption {
      type = types.package;
      default = pkgs.sentinelagent;
      defaultText = literalExpression "pkgs.sentinelagent";
      description = "SentinelOne agent package (26.x, see mypkgs/sentinelagent).";
    };
    sentinelOneManagementTokenPath = mkOption {
      type = types.path;
      example = "/run/secrets/s1_mgmt_token";
      description = "File with the base64 management token (JSON with site_key and url).";
    };
    dataDir = mkOption {
      type = types.path;
      default = "/var/lib/sentinelone";
    };
  };

  config = mkIf cfg.enable {
    users.users.sentinelone = {
      isSystemUser = true;
      # created by the init script, which expects an empty dataDir
      home = "${cfg.dataDir}/home";
      createHome = false;
      shell = "${pkgs.shadow}/bin/nologin";
      group = "sentinelone";
    };
    users.groups.sentinelone = { };

    # The bind mount below needs dataDir to exist before the init service ran.
    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0755 sentinelone sentinelone -"
    ];

    systemd.services.sentinelone-init = {
      wantedBy = [ "sentinelone.service" ];
      before = [ "sentinelone.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${getExe initScript}";
      };
    };

    environment.systemPackages = [
      cfg.package
      sentinelctlScript
    ];

    # dataDir (writable, filled by sentinelone-init) is bind-mounted on
    # /opt/sentinelone, with the read-only parts of the package mounted over it.
    systemd.mounts = [
      {
        what = cfg.dataDir;
        where = "/opt/sentinelone";
        type = "none";
        options = "bind";
      }
    ]
    ++ map mkBindMount mountPaths;

    # Mirrors /opt/sentinelone/configuration/sentinelone.service from the
    # 26.1.1.31 .deb (see notes/sentinelone-26.1.1.31-service.md). Additions:
    # `path` and the mounts above that provide a writable /opt/sentinelone
    # (lib is copied into dataDir: the agent writes lib/libtracer_load.json).
    systemd.services.sentinelone = {
      description = "Monitor SentinelOne Agent";
      after = [
        "uptrack-prefetch.service"
        "uptrack.service"
      ];
      path = [
        pkgs.coreutils-full
        pkgs.gawk
        pkgs.zlib
        pkgs.libelf
        pkgs.bash
        pkgs.dmidecode
        pkgs.nftables
      ];
      # libz.so.1 for the unpatched libbpf.so
      environment.LD_LIBRARY_PATH = makeLibraryPath [ pkgs.zlib ];
      unitConfig = {
        RefuseManualStop = "yes";
        StartLimitIntervalSec = 90;
        StartLimitBurst = 4;
        RequiresMountsFor = map (path: "/opt/sentinelone/${path}") mountPaths;
      };
      serviceConfig = {
        WorkingDirectory = "/opt/sentinelone/bin";
        Type = "exec";
        ExecStart = "/opt/sentinelone/bin/sentinelone-agent";
        WatchdogSec = "30s";
        Restart = "on-failure";
        RestartSec = 4;
        MemoryAccounting = true;
        ExecStop = "${getExe sentinelctlFhs} control stop";
        NotifyAccess = "all";
        TasksMax = "infinity";
      };
      wantedBy = [ "multi-user.target" ];
    };
  };
}
