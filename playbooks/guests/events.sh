#!/usr/bin/env bash
# guests events (playbook.json says what it takes; h9g STANDARD.md §7.12):
# the cluster's task log (pvesh get /cluster/tasks, every 5 s in one perl
# process on the host), each task as it ends: guest tasks name the VMID.
set -euo pipefail
# shellcheck disable=SC2034  # read by lib/pve.sh
PVE_ON=list
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
once=0
[ "${H9G_IN_ONCE:-0}" != 1 ] || once=1
prog="use constant ONCE => $once; "$(cat <<'PERL'
$| = 1; my %seen; my $since = ONCE ? 0 : time() - 600;
while (1) {
  my $json = `pvesh get /cluster/tasks --output-format json 2>/dev/null`;
  my $tasks = eval { decode_json($json) } || [];
  for my $t (sort { ($a->{endtime} // 0) <=> ($b->{endtime} // 0) } @$tasks) {
    next unless defined $t->{endtime} && defined $t->{status};       # still running
    next if $seen{$t->{upid}}++ || $t->{endtime} < $since;
    my $st = $t->{status};
    my $level = $st eq "OK" ? "info" : $st =~ /^WARNINGS/ ? "warn" : "error";
    my $id = $t->{id} // "";
    my @f = (sprintf("%.3f", $t->{endtime}), ($id =~ /^\d+$/ ? "guest" : "host"), $id, $t->{type} // "",
             $level, ($t->{user} // "") . " on " . ($t->{node} // "") . ": $st");
    s/[\t\r\n]/ /g for @f;
    print join("\t", "::h9g row", @f), "\n";
  }
  last if ONCE;
  sleep 5;
}
PERL
)
rc=0
ssh_run "command -v pvesh >/dev/null 2>&1 && command -v perl >/dev/null 2>&1" || rc=$?
case "$rc" in
  0) ;;
  255) exit 255 ;;                              # ssh said why (unreachable, refused): h9g tries again later
  *) echo "no pvesh or perl on $SSH_DEST: no task events"; exit 0 ;;
esac
ssh_follow "perl -MJSON::PP -e $(sh_quote "$prog")"
