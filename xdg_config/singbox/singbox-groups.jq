if (.groups.US // []) == [] then
  error("no verified US exit; keeping the existing config")
else
  .outbounds as $nodes
  | [.groups | to_entries[] | {
      type: "urltest", tag: .key, outbounds: .value,
      url: "https://www.gstatic.com/generate_204", interval: "3m", tolerance: 50,
      idle_timeout: "10m", interrupt_exist_connections: false
    }] as $groups
  | $base[0]
  | if $log_output != "" then .log.output = $log_output else . end
  | .outbounds = ((.outbounds | map(select(.tag != "US"))) + $groups + $nodes)
end
