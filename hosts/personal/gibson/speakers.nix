# The desk speakers: the BenQ EX2780Q's own 2.1 speakers over HDMI and a
# pair of Sanyun SW102s on the motherboard's analog out, played together
# as one "HDMI / External" output.
#
# Each speaker gets its own PipeWire filter chain (EQ plus a delay), and a
# combine stream sends the same audio to both chains. The values below were
# measured at the desk chair with an SM7B pointed at the ceiling.
# `speaker-tune` changes them live, and anything that sounds better goes
# back in here.
#
# Measured, the two pairs split the work like a 2.1 system. The EX2780Q's
# woofer carries the bass, and the SW102s are 7-13 dB louder than the
# monitor everywhere above 300 Hz.
{ lib, pkgs, ... }:
let
  monitorSink = "alsa_output.pci-0000_08_00.1.hdmi-stereo";
  sidesSink = "alsa_output.pci-0000_0a_00.4.analog-stereo";

  # Every filter is a PipeWire builtin biquad. Gains are in dB, Freq in Hz.
  speakers = {
    sides = {
      description = "Side speakers";
      target = sidesSink;
      # The monitor's sound reaches the chair 2.6 ms after the SW102s'.
      # Around 200 Hz, where both pairs are about as loud, that is half a
      # wavelength, so lining them up gives the bass back about half a dB.
      delayMs = 2.6;
      filters = [
        # The SW102s put out almost nothing below here, so this only keeps
        # them from straining and distorting at volume
        {
          name = "rumble";
          label = "bq_highpass";
          control = {
            Freq = 70.0;
            Q = 0.707;
          };
        }
      ];
    };

    monitor = {
      description = "Monitor speakers";
      target = monitorSink;
      delayMs = 0.0;
      filters = [
        # Together the pairs fall away below 300 Hz, by 6-7 dB at
        # 100-200 Hz. Lifting the monitor's woofer brings that up by about
        # 3 dB, and asking it for more barely gains anything. If the
        # monitor rattles at high volume, lower Gain. The boost has no
        # headroom taken off first, so loud bass near full volume can also
        # clip, which sounds like distortion rather than a rattle.
        {
          name = "bass";
          label = "bq_lowshelf";
          control = {
            Freq = 250.0;
            Q = 0.707;
            Gain = 6.0;
          };
        }
      ];
    };
  };

  maxDelay = 0.1;

  chainNode = key: "speaker_eq.${key}";

  filterChain = key: speaker: {
    name = "libpipewire-module-filter-chain";
    args = {
      "node.description" = "${speaker.description} (EQ)";
      "media.name" = "${speaker.description} (EQ)";
      "audio.channels" = 2;
      "audio.position" = [
        "FL"
        "FR"
      ];
      # One mono chain, which filter-chain copies for each channel
      "filter.graph" =
        let
          nodes = map (f: f // { type = "builtin"; }) speaker.filters ++ [
            {
              type = "builtin";
              name = "delay";
              label = "delay";
              config."max-delay" = maxDelay;
              # A float divisor, so a whole-number delayMs isn't rounded
              # down to no delay by integer division
              control."Delay (s)" = speaker.delayMs / 1000.0;
            }
          ];
          names = map (n: n.name) nodes;
        in
        {
          inherit nodes;
          links = lib.zipListsWith (a: b: {
            output = "${a}:Out";
            input = "${b}:In";
          }) (lib.init names) (lib.tail names);
          inputs = [ "${lib.head names}:In" ];
          outputs = [ "${lib.last names}:Out" ];
        };
      "capture.props" = {
        "node.name" = chainNode key;
        "media.class" = "Audio/Sink";
        # Never picked as the default output over the combined one
        "priority.session" = 0;
      };
      "playback.props" = {
        "node.name" = "${chainNode key}.out";
        "target.object" = speaker.target;
        # Lets the card suspend when nothing plays
        "node.passive" = true;
        # If the card is missing, waits for it rather than falling back to
        # the default output, which would feed the chain back into itself
        "node.dont-fallback" = true;
      };
    };
  };

  combined = {
    name = "libpipewire-module-combine-stream";
    args = {
      "combine.mode" = "sink";
      "node.name" = "HDMI_External";
      "node.description" = "HDMI / External";
      # Evens out the latency PipeWire knows about between HDMI and analog
      "combine.latency-compensate" = true;
      "combine.props" = {
        "audio.position" = [
          "FL"
          "FR"
        ];
        # Makes it WirePlumber's default when no default sink has been
        # chosen (or the chosen one is missing)
        "priority.session" = 2000;
      };
      "stream.rules" = [
        {
          matches = map (key: {
            "media.class" = "Audio/Sink";
            "node.name" = chainNode key;
          }) (lib.attrNames speakers);
          actions.create-stream = {
            "combine.audio.position" = [
              "FL"
              "FR"
            ];
            "audio.position" = [
              "FL"
              "FR"
            ];
          };
        }
      ];
    };
  };

  speaker-tune = pkgs.writeShellApplication {
    name = "speaker-tune";
    runtimeInputs = with pkgs; [
      bc
      coreutils
      jq
      pipewire
      sox
    ];
    text = ''
      defaults=${lib.escapeShellArg (builtins.toJSON speakers)}

      usage() {
        cat <<'EOF'
      Tune the desk speakers live. Changes last until PipeWire restarts;
      copy the values you like into hosts/personal/gibson/speakers.nix.

        speaker-tune                      show the current values
        speaker-tune delay                line the two speakers up by ear
        speaker-tune compare              switch between tuned and flat EQ
        speaker-tune set SPEAKER FILTER:CONTROL VALUE
                                          e.g. set monitor bass:Gain 4

      Speakers: sides, monitor
      EOF
      }

      node_id() {
        pw-dump | jq -r --arg n "speaker_eq.$1" \
          '.[] | select(.info.props."node.name" == $n) | .id' | head -n1
      }

      not_running() {
        cat >&2 <<'EOF'
      The speaker EQ isn't running. PipeWire loads it only when it starts,
      and with lingering on it keeps running across logouts, so after
      switching to a config that adds or changes it, run:

        systemctl --user restart pipewire pipewire-pulse wireplumber
      EOF
        exit 1
      }

      require_running() {
        local key
        for key in sides monitor; do
          if [ -z "$(node_id "$key")" ]; then
            not_running
          fi
        done
      }

      set_control() {
        local id
        id=$(node_id "$1")
        if [ -z "$id" ]; then
          not_running
        fi
        pw-cli set-param "$id" Props "{ params = [ \"$2\" $3 ] }" >/dev/null
      }

      show() {
        local key
        for key in sides monitor; do
          echo "$key:"
          # Only the controls speakers.nix sets, not the ones PipeWire
          # derives from them
          pw-dump | jq -r --arg n "speaker_eq.$key" --argjson d "$defaults" '
            ([$d[$n | ltrimstr("speaker_eq.")].filters[]
              | .name as $f | .control | keys[] | "\($f):\(.)"]
              + ["delay:Delay (s)"]) as $wanted
            | [.[] | select(.info.props."node.name" == $n)] as $nodes
            | if $nodes == [] then "  (not running)" else
                $nodes[0].info.params.Props[] | select(.params) | .params as $p
                | range(0; $p | length; 2)
                | select($p[.] as $k | $wanted | index($k))
                | "  \($p[.]) = \($p[. + 1])"
              end'
        done
      }

      seconds() {
        printf '%.5f' "$(echo "scale=5; $1 / 1000" | bc)"
      }

      # Positive delays the sides, negative delays the monitor
      apply_delay() {
        local ms=$1
        if [ "$(echo "$ms >= 0" | bc)" = 1 ]; then
          set_control sides "delay:Delay (s)" "$(seconds "$ms")"
          set_control monitor "delay:Delay (s)" 0
        else
          set_control sides "delay:Delay (s)" 0
          set_control monitor "delay:Delay (s)" "$(seconds "-1 * $ms")"
        fi
      }

      # Global, as the exit trap that stops the clicks runs after delay returns
      tmp=""
      player=""
      cleanup() {
        if [ -n "$player" ]; then
          kill "$player" 2>/dev/null || true
        fi
        if [ -n "$tmp" ]; then
          rm -rf "$tmp"
        fi
      }
      trap cleanup EXIT

      delay() {
        local click ms key
        require_running
        tmp=$(mktemp -d)
        click=$tmp/click.wav
        # A short burst of noise, the same in both channels, then silence
        sox -n -r 48000 -c 2 "$click" synth 0.004 pinknoise gain -6 pad 0 0.5
        ( while true; do pw-play --target HDMI_External "$click"; done ) &
        player=$!

        ms=$(jq -r '.sides.delayMs - .monitor.delayMs' <<<"$defaults")
        cat <<'EOF'
      Sit where you normally sit. A click plays through both speakers.

      Raise the delay until the click stops sounding doubled or smeared and
      instead sounds like one sharp tick, ideally from the middle of the
      monitor. If it gets worse straight away, go below zero instead.

        up/down     1 ms      right/left  0.2 ms      q  done
      EOF
        apply_delay "$ms"
        while true; do
          printf '\r  delay: %6.1f ms ' "$ms"
          IFS= read -rsn1 key
          if [ "$key" = $'\e' ]; then
            read -rsn2 key
          fi
          case "$key" in
            "[A") ms=$(echo "$ms + 1" | bc) ;;
            "[B") ms=$(echo "$ms - 1" | bc) ;;
            "[C") ms=$(echo "$ms + 0.2" | bc) ;;
            "[D") ms=$(echo "$ms - 0.2" | bc) ;;
            q) break ;;
            *) continue ;;
          esac
          if [ "$(echo "$ms > ${toString (maxDelay * 1000)} || $ms < -${toString (maxDelay * 1000)}" | bc)" = 1 ]; then
            ms=$(echo "if ($ms > 0) ${toString (maxDelay * 1000)} else -${toString (maxDelay * 1000)}" | bc)
          fi
          apply_delay "$ms"
        done
        echo
        echo
        if [ "$(echo "$ms >= 0" | bc)" = 1 ]; then
          echo "In speakers.nix, set sides.delayMs = $ms;"
        else
          echo "In speakers.nix, set monitor.delayMs = $(echo "-1 * $ms" | bc);"
        fi
      }

      # Sets every filter to the values in speakers.nix, or to no change
      apply_eq() {
        local flat=$1 key name control value
        while IFS=$'\t' read -r key name control value; do
          set_control "$key" "$name:$control" "$value"
        done < <(jq -r --argjson flat "$flat" '
          to_entries[] | .key as $k | .value.filters[]
          | .name as $n | .label as $l | .control | to_entries[]
          | if $flat and .key == "Gain" then .value = 0
            elif $flat and $l == "bq_highpass" and .key == "Freq" then .value = 10
            else . end
          | [$k, $n, .key, .value] | @tsv' <<<"$defaults")
      }

      compare() {
        local flat=false key
        require_running
        cat <<'EOF'
      Play something you know well. Space switches between the tuned EQ and
      no EQ, so you can hear what the tuning does. The delay is left alone.

        space  switch      q  done (keeps the tuned EQ)
      EOF
        apply_eq false
        while true; do
          if [ "$flat" = true ]; then
            printf '\r  now playing: no EQ    '
          else
            printf '\r  now playing: tuned EQ '
          fi
          IFS= read -rsn1 key
          case "$key" in
            " ")
              if [ "$flat" = true ]; then flat=false; else flat=true; fi
              apply_eq "$flat"
              ;;
            q) break ;;
          esac
        done
        apply_eq false
        echo
      }

      case "''${1:-show}" in
        show) show ;;
        delay) delay ;;
        compare) compare ;;
        set)
          if [ $# -ne 4 ]; then
            usage >&2
            exit 1
          fi
          set_control "$2" "$3" "$4"
          ;;
        -h | --help | help) usage ;;
        *)
          usage >&2
          exit 1
          ;;
      esac
    '';
  };
in
{
  services.pipewire.extraConfig.pipewire."60-gibson-speakers" = {
    "context.modules" = lib.mapAttrsToList filterChain speakers ++ [ combined ];
  };

  environment.systemPackages = [ speaker-tune ];
}
