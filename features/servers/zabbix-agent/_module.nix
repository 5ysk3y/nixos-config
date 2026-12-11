{ pkgs, ... }:
{
  # Hostname is deliberately NOT set here — it has to match a host's existing
  # Zabbix inventory entry exactly (case, domain suffix and all), which this
  # shared module has no way to know. Each host sets it via
  # services.zabbixAgent.settings.Hostname on top of this.
  services.zabbixAgent = {
    enable = true;
    package = pkgs.zabbix70.agent2;
    server = "192.168.10.3";
    # No LogFile: the NixOS module sets LogType = "console", so the agent
    # logs to the journal (journalctl -u zabbix-agent)
    # No ServerActive: no item on this host is an active check, and the
    # service VLAN isn't allowed to reach theMonitor's port 10051.
    settings = {
      PluginSocket = "/run/zabbix/agent.plugin.sock";
      ControlSocket = "/run/zabbix/zabbix_agent2.sock";
      Include = "/etc/zabbix/zabbix_agent2.d/plugins.d/*.conf";
    };
  };

  # To ensure the plugins directory above exists
  systemd.tmpfiles.rules = [
    "d /etc/zabbix/zabbix_agent2.d/plugins.d 0755 root root -"
    "d /run/zabbix 0755 zabbix-agent zabbix-agent -"
  ];

  # The Zabbix server polls the agent
  features.system.firewallAllowlist."10050" = [ "192.168.10.3" ];
}
