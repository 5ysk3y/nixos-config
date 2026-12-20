{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.features.home.hyprland.keepAwake;

  # Decides whether idle sleep may happen. hypridle's own inhibitors (video,
  # fullscreen games, waybar's idle_inhibitor) pause every listener, monitors
  # included. These only hold off the sleep at the end, so the displays still
  # dim, lock and turn off while music plays, an SSH session is open, or
  # keep-awake is on.
  #
  # The manual switch is a file in $XDG_RUNTIME_DIR, which only this user
  # can write and which is gone after a reboot. It holds "forever" or the
  # epoch second it runs out. Over SSH, keep-awake works as it does locally,
  # and the SSH session itself already holds off sleep while it's open.
  keepAwake = pkgs.writeShellApplication {
    name = "keep-awake";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      pipewire
      procps
      systemd
    ];
    text = ''
      flag="''${XDG_RUNTIME_DIR:?}/keep-awake"
      sinks=${lib.escapeShellArg (builtins.toJSON cfg.audioSinks)}

      usage() {
        echo "usage: keep-awake [status | on [DURATION] | off | toggle | blockers | waybar]" >&2
        echo "DURATION is a systemd time span, such as 3h or 1h30min; without it, on lasts" >&2
        echo "until switched off. toggle switches on for 4h." >&2
        exit 2
      }

      # Prints "forever" or the expiry time, or nothing if the switch is off.
      # Clears a switch that has run out or holds anything else.
      manual() {
        local until
        # A toggle can remove the file between a check and the read
        until=$(cat "$flag" 2>/dev/null) || return 0
        if [ "$until" = forever ]; then
          echo forever
        elif [[ $until =~ ^[0-9]+$ ]] && [ "$until" -gt "$(date +%s)" ]; then
          date -d "@$until" +%H:%M
        else
          rm -f "$flag"
        fi
      }

      # One line per reason idle sleep is held off; exits 1 if there's none.
      blockers() {
        local found=1 line m s
        say() {
          echo "$1"
          found=0
        }

        m=$(manual)
        if [ "$m" = forever ]; then
          say "keep-awake is on"
        elif [ -n "$m" ]; then
          say "keep-awake is on until $m"
        fi

        # SSH and other remote logins. A session left "closing" by a process
        # that outlived the connection, such as tmux, doesn't count.
        for s in $(loginctl show-user "$(id -un)" -p Sessions --value 2>/dev/null); do
          if [ "$(loginctl show-session "$s" -p Remote --value)" = yes ] &&
            [ "$(loginctl show-session "$s" -p State --value)" != closing ]; then
            say "remote session $s ($(loginctl show-session "$s" -p Service --value))"
          fi
        done

        # A running app stream linked to one of the sinks. Streams without an
        # application.name are PipeWire's own filter-chain plumbing, which
        # runs whenever its sink does.
        while IFS= read -r line; do
          say "$line"
        done < <(pw-dump 2>/dev/null | jq -r --argjson sinks "$sinks" '
          (map(select(.type == "PipeWire:Interface:Node")) | map({ key: (.id | tostring), value: .info }) | from_entries) as $node
          | [ .[] | select(.type == "PipeWire:Interface:Link") | .info
              | { src: $node[."output-node-id" | tostring], dst: $node[."input-node-id" | tostring] }
              | select(.src and .dst)
              | select(.src.props["media.class"] == "Stream/Output/Audio" and .src.state == "running" and .src.props["application.name"])
              | select(.dst.props["media.class"] == "Audio/Sink")
              | select($sinks == [] or any(.dst.props["node.name"], .dst.props["node.description"]; . as $n | $sinks | index($n)))
              | "audio: \(.src.props["application.name"]) on \(.dst.props["node.description"] // .dst.props["node.name"])"
            ] | unique | .[]')

        # Anything holding a blocking sleep lock: backups, rebuilds.
        while IFS= read -r line; do
          say "$line"
        done < <(busctl --json=short call org.freedesktop.login1 /org/freedesktop/login1 \
          org.freedesktop.login1.Manager ListInhibitors 2>/dev/null | jq -r '
            .data[0][] | select(.[3] == "block" and (.[0] | split(":") | index("sleep")))
            | "\(.[1]): \(.[2])"')

        return "$found"
      }

      # Not -x: the running process is the wrapper's .waybar-wrapped
      refresh() {
        pkill -RTMIN+10 waybar 2>/dev/null || true
      }

      status() {
        local m reasons line
        m=$(manual)
        if [ -z "$m" ]; then
          echo "keep-awake: off"
        elif [ "$m" = forever ]; then
          echo "keep-awake: on"
        else
          echo "keep-awake: on until $m"
        fi
        if reasons=$(blockers); then
          echo "Idle sleep is held off by:"
          while IFS= read -r line; do
            echo "  - $line"
          done <<<"$reasons"
        else
          echo "Nothing holds off idle sleep."
        fi
      }

      on() {
        local until=forever us
        if [ -n "''${1:-}" ]; then
          us=$(systemd-analyze timespan "$1" 2>/dev/null | sed -n 's/^ *μs: //p') || true
          [[ $us =~ ^[0-9]+$ ]] && [ "$us" -gt 0 ] || usage
          until=$(($(date +%s) + us / 1000000))
        fi
        echo "$until" >"$flag"
      }

      case "''${1:-status}" in
        status) status ;;
        on)
          on "''${2:-}"
          refresh
          status
          ;;
        off)
          rm -f "$flag"
          refresh
          status
          ;;
        toggle)
          # Waybar's click: a time limit, so a forgotten switch doesn't
          # keep the PC from sleeping for good. "on" alone stays on.
          if [ -n "$(manual)" ]; then rm -f "$flag"; else on 4h; fi
          refresh
          ;;
        blockers) blockers ;;
        waybar)
          m=$(manual)
          if reasons=$(blockers); then
            tooltip="Idle sleep held off by:"$'\n'"$reasons"
          else
            tooltip="Nothing holds off idle sleep"
          fi
          # Jacked in when on, a live bolt when something else holds the
          # power on, unplugged when sleep may happen (Material Design
          # power-plug, lightning-bolt and power-plug-off).
          if [ -n "$m" ]; then
            class=on icon=$(printf '\U000F06A5')
          elif [ -n "''${reasons:-}" ]; then
            class=auto icon=$(printf '\U000F140B')
          else
            class=off icon=$(printf '\U000F06A6')
          fi
          jq -cn --arg text "$icon" --arg class "$class" --arg tooltip "$tooltip" \
            '{ text: $text, alt: $class, class: $class, tooltip: $tooltip }'
          ;;
        *) usage ;;
      esac
    '';
  };
in
{
  options.features.home.hyprland.keepAwake = {
    audioSinks = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "HDMI / External" ];
      description = ''
        Sinks, by node.name or node.description, whose playback holds off
        idle sleep. The displays still dim, lock and turn off. Empty means
        any sink.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = keepAwake;
      description = "The keep-awake command, for hypridle and Waybar.";
    };
  };

  config.home.packages = [ keepAwake ];
}
