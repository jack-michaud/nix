# Nightly backup of Claude Code transcripts (~/.claude/projects) and the
# CCSA session database, to a local folder and over ssh to another machine.
# Copy only: see claude-backup.sh. Pairs with cleanupPeriodDays = 36500 in
# modules/shared/dev/coding-agents, which stops Claude Code deleting them.
{ config, lib, pkgs, ... }:

with lib;
with lib.my;
let
  cfg = config.modules.services.claude-backup;
  home = config.user.home;
  script = pkgs.writeShellApplication {
    name = "claude-backup";
    runtimeInputs = with pkgs; [ sqlite rsync coreutils ];
    text = builtins.readFile ./claude-backup.sh;
  };
in {
  options.modules.services.claude-backup = {
    enable = mkBoolOpt false;
    ccsaDb = mkOpt' (types.nullOr types.str) null
      "Path to ccsa.db (backed up with sqlite3 .backup); null skips it.";
    dest = mkOpt' types.str "${home}/Backups/claude/${config.environment.variables.NIX_FLAKE_HOST}"
      "Local archive folder.";
    remote = mkOpt' (types.nullOr types.str) null
      "rsync target host:path for the off-machine copy; null = local only.";
    hour = mkOpt types.int 3;
    minute = mkOpt types.int 30;
  };

  config = mkIf cfg.enable {
    environment.systemPackages = [ script ];  # run by hand: `claude-backup`
    launchd.user.agents.claude-backup = {
      serviceConfig = {
        ProgramArguments = [ "${script}/bin/claude-backup" ];
        # launchd runs a missed calendar job when the Mac wakes.
        StartCalendarInterval = [{ Hour = cfg.hour; Minute = cfg.minute; }];
        EnvironmentVariables = {
          CLAUDE_BACKUP_PROJECTS = "${home}/.claude/projects";
          CLAUDE_BACKUP_CCSA_DB = if cfg.ccsaDb == null then "" else cfg.ccsaDb;
          CLAUDE_BACKUP_DEST = cfg.dest;
          CLAUDE_BACKUP_REMOTE = if cfg.remote == null then "" else cfg.remote;
        };
        StandardOutPath = "${home}/Library/Logs/claude-backup.log";
        StandardErrorPath = "${home}/Library/Logs/claude-backup.log";
        LowPriorityIO = true;
        Nice = 10;
      };
    };
  };
}
