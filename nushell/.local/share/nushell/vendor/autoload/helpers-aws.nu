# aws-helpers.nu
# ---------------------------------------------------------------
# Sourced automatically via config.nu autoload or manual source.
#
# Available commands:
#   awsq                         Query AWS with JSON + nushell + tab completion
#   tf-inspect                   Search terraform state by keyword
#   aws-host-info HOSTNAME       Resolve hostname → full AWS instance record
#   aws-sg-rules HOSTNAME        Security group rules for an instance
#   aws-host-info-v2 HOSTNAME    Same as host-info, resilient resolver
# ---------------------------------------------------------------


# ──────────────────────────────────────────────
# AWSQ — Query AWS with JSON + nushell + tab completion
# ──────────────────────────────────────────────

# Completer: calls carapace but swaps "awsq" → "aws"
# so carapace returns AWS subcommand completions
def awsq-completer [place: record] {
  let fixed_spans = ["aws"] | append ($place.command | skip 1)
  CARAPACE_LENIENT=1 carapace $fixed_spans.0 nushell ...$fixed_spans | from json
}

@complete awsq-completer
def --wrapped awsq [
  --profile: string = "data-lake"
  ...args: string
] {
  # Safety: show which account you're hitting (stderr so it doesn't collide with output)
  let identity = ^aws sts get-caller-identity --profile $profile --output json | from json
  print --stderr $"󰅂 Account: ($identity.Account) | Profile: ($profile)"

  # Try JSON output first; fall back to raw text
  let result = ^aws ...$args --profile $profile --output json err>| null
  let parsed = $result | try { from json }
  if $parsed != null {
    $parsed
  } else {
    # Raw text fallback — try to parse into structured rows
    # Handles common AWS plaintext formats like `s3 ls`
    let lines = ($result | lines | where {|l| not ($l | str trim | is-empty)})
    let parsed_lines = ($lines | try {
      each {|l|
        # s3 ls format: "2026-06-10 17:59:01 bucket-name"
        $l | parse -r '(?P<date>\d{4}-\d{2}-\d{2})\s+(?P<time>\d{2}:\d{2}:\d{2})\s+(?P<name>\S+)\s*(?P<extra>.*)'
      } | flatten
    } catch {
      # If parse fails, return the raw lines as a simple list
      $lines | wrap raw_output
    })
    $parsed_lines
  }
}


# ──────────────────────────────────────────────
# TF-INSPECT — Search terraform state by keyword
# ──────────────────────────────────────────────

def tf-inspect [search: string] {
  let state = ^terraform show -json | from json
  let root = $state.values.root_module.resources? | default []
  let children = $state.values.root_module.child_modules? | default []
    | each {|m| $m.resources? | default [] }
    | flatten
    | default []
  $root | append $children
    | where ($it.address? | default "" | str contains $search)
    | select address type name mode
}


# ──────────────────────────────────────────────
# EC2 Instance Helpers
# ──────────────────────────────────────────────

# Resolve hostname -> IPv4, trying a few common approaches
def aws-resolve-ip [hostname: string] {
  # If it's already an IP, return it directly
  if ($hostname =~ '^\d+\.\d+\.\d+\.\d+$') { return $hostname }

  let from_dig_search = (
    try { dig +short +search $hostname } catch { "" }
      | lines
      | where {|l| $l =~ '^\d+\.\d+\.\d+\.\d+$' }
      | try { first } catch { null }
  )
  if $from_dig_search != null { return $from_dig_search }

  let from_dig_plain = (
    try { dig +short $hostname } catch { "" }
      | lines
      | where {|l| $l =~ '^\d+\.\d+\.\d+\.\d+$' }
      | try { first } catch { null }
  )
  if $from_dig_plain != null { return $from_dig_plain }

  let from_nslookup = (
    try { nslookup $hostname } catch { "" }
      | lines
      | where {|l| $l =~ 'Address:\s+\d+\.\d+\.\d+\.\d+$' }
      | each {|l| ($l | parse -r 'Address:\s+(?<ip>\d+\.\d+\.\d+\.\d+)$' | get ip | try { first } catch { null }) }
      | where {|x| $x != null }
      | try { first } catch { null }
  )
  $from_nslookup
}

# Resolve hostname → full structured AWS instance record
def aws-host-info [
    hostname: string
    --profile: string = ""
] {

    let effective_profile = if ($profile | is-empty) { $env.AWS_PROFILE? | default "" } else { $profile }
    let ip = (aws-resolve-ip $hostname)

    if $ip == null {
      error make { msg: $"Could not resolve '($hostname)' \(dig/nslookup empty\). Are you on VPN / correct DNS search suffix?" }
    }

    print $"✓ Resolved ($hostname) → ($ip)  \(profile: ($effective_profile)\)"

    let reservations = (
      (aws ec2 describe-instances
        --filters $"Name=private-ip-address,Values=($ip)"
        --profile $effective_profile
        --output json)
      | from json
      | get Reservations
    )

    if ($reservations | is-empty) {
      error make {msg: $"No EC2 instance found with private IP ($ip)"}
    }

    let instance = ($reservations | first | get Instances | first)

    let name_tag = (
      $instance.Tags
        | where Key == "Name"
        | get Value
        | first
    )

    let volume_ids = ($instance.BlockDeviceMappings | each {|b| $b.Ebs.VolumeId})

    let volumes = if ($volume_ids | is-empty) { [] } else {
      (aws ec2 describe-volumes
        --volume-ids ...$volume_ids
        --profile $effective_profile
        --output json
        | from json
        | get Volumes
        | each {|v|
          let mapping = (p
            $instance.BlockDeviceMappings
              | where {|b| $b.Ebs.VolumeId == $v.VolumeId}
              | first
          )
          {
            device:    $mapping.DeviceName
            volume_id: $v.VolumeId
            size_gb:   $v.Size
            type:      $v.VolumeType
            iops:      ($v | get Iops? | default "n/a")
            encrypted: $v.Encrypted
          }
        })
    }

    let security_groups = (
      $instance.SecurityGroups
        | each {|sg| {id: $sg.GroupId, name: $sg.GroupName}}
    )

    {
      hostname:        $hostname
      private_ip:      $ip
      name:            $name_tag
      instance_id:     $instance.InstanceId
      instance_type:   $instance.InstanceType
      state:           $instance.State.Name
      az:              $instance.Placement.AvailabilityZone
      platform:        ($instance | get Platform? | default "linux")
      profile_used:    $effective_profile
      security_groups: $security_groups
      volumes:         $volumes
    }
}

# Fetch inbound + outbound security group rules for all SGs on an instance
def aws-sg-rules [
    hostname: string
    --profile: string = ""
] {
    let effective_profile = if ($profile | is-empty) { $env.AWS_PROFILE } else { $profile }
    let info = (aws-host-info $hostname --profile $effective_profile)
    let sg_ids = ($info.security_groups | get id)

    (aws ec2 describe-security-groups
      --group-ids ...$sg_ids
      --profile $effective_profile
      --output json
      | from json
      | get SecurityGroups
      | each {|sg|
        {
          id:   $sg.GroupId
          name: $sg.GroupName
          inbound: ($sg.IpPermissions | each {|r|
            {
              protocol:  ($r.IpProtocol | if $in == "-1" { "all" } else { $in })
              from_port: ($r | get FromPort? | default "any")
              to_port:   ($r | get ToPort?   | default "any")
              cidrs:     ($r.IpRanges | get CidrIp)
            }
          })
          outbound: ($sg.IpPermissionsEgress | each {|r|
            {
              protocol:  ($r.IpProtocol | if $in == "-1" { "all" } else { $in })
              from_port: ($r | get FromPort? | default "any")
              to_port:   ($r | get ToPort?   | default "any")
              cidrs:     ($r.IpRanges | get CidrIp)
            }
          })
        }
      })
}

# Same output as aws-host-info, but resolver is resilient
def aws-host-info-v2 [
    hostname: string
    --profile: string = ""
] {
    let effective_profile = if ($profile | is-empty) { $env.AWS_PROFILE } else { $profile }
    let ip = (aws-resolve-ip $hostname)

    if $ip == null {
      error make { msg: $"Could not resolve '($hostname)' \(dig/nslookup empty\). Are you on VPN / correct DNS search suffix?" }
    }

    print $"✓ Resolved ($hostname) → ($ip)  \(profile: ($effective_profile)\)"

    let reservations = (
      (aws ec2 describe-instances
        --filters $"Name=private-ip-address,Values=($ip)"
        --profile $effective_profile
        --output json)
      | from json
      | get Reservations
    )

    if ($reservations | is-empty) {
      error make { msg: $"No EC2 instance found with private IP ($ip)" }
    }

    let instance = ($reservations | first | get Instances | first)

    let name_tag = (
      $instance.Tags
        | where Key == "Name"
        | get Value
        | first
    )

    let volume_ids = ($instance.BlockDeviceMappings | each {|b| $b.Ebs.VolumeId})

    let volumes = if ($volume_ids | is-empty) { [] } else {
      (aws ec2 describe-volumes
        --volume-ids ...$volume_ids
        --profile $effective_profile
        --output json
        | from json
        | get Volumes
        | each {|v|
          let mapping = (
            $instance.BlockDeviceMappings
              | where {|b| $b.Ebs.VolumeId == $v.VolumeId}
              | first
          )
          {
            device:    $mapping.DeviceName
            volume_id: $v.VolumeId
            size_gb:   $v.Size
            type:      $v.VolumeType
            iops:      ($v | get Iops? | default "n/a")
            encrypted: $v.Encrypted
          }
        })
    }

    let security_groups = (
      $instance.SecurityGroups
        | each {|sg| { id: $sg.GroupId, name: $sg.GroupName } }
    )

    {
      hostname:        $hostname
      private_ip:      $ip
      name:            $name_tag
      instance_id:     $instance.InstanceId
      instance_type:   $instance.InstanceType
      state:           $instance.State.Name
      az:              $instance.Placement.AvailabilityZone
      platform:        ($instance | get Platform? | default "linux")
      profile_used:    $effective_profile
      security_groups: $security_groups
      volumes:         $volumes
    }
}
