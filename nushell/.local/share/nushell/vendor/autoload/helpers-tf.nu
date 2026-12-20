# tf-helpers.nu
# ---------------------------------------------------------------
# Sourced automatically via config.nu:
#   source ~/scripts/tf-helpers.nu
#
# Available commands:
#   tfp                          plan + convert to JSON in one step
#   tfp --target RESOURCE        targeted plan
#   tfp --var-file FILE          plan with explicit varfile
#   tf-save-json                 convert existing tfplan.out to JSON
#   tf-resource-location FILE    find which .tf file a resource lives in
#   tf-show-changes FILE         show field-by-field before/after diff
# ---------------------------------------------------------------


# Run terraform plan and convert to JSON in one step.
# Replaces the two-step: terraform plan -out=tfplan.out; tf-save-json
#
# Usage:
#   tfp
#   tfp --target aws_lb_listener.frontend_https
#   tfp --var-file tfvars/production.tfvars
#   tfp --target aws_s3_bucket.logs --var-file tfvars/production.tfvars
def tfp [
    --target:   string = ""
    --var-file: string = ""
    plan_bin:   path   = "tfplan-referencefile.out"
    output:     path   = "tfplan-referencefile.json"
] {
    # Build optional flag lists — spread operator unpacks them into
    # separate CLI arguments. Empty list = no extra flags passed.
    let target_args  = if ($target   | is-empty) { [] } else { ["--target"   $target] }
    let varfile_args = if ($var_file | is-empty) { [] } else { ["--var-file" $var_file] }

    print "→ Running terraform plan..."
    (terraform plan -out=($plan_bin) ...$target_args ...$varfile_args)

    print "→ Converting to JSON..."
    (terraform show -json $plan_bin | save -f $output)

    print $"✓ Done — query with: tf-show-changes ($output)"
}


# Convert an existing binary plan file to JSON.
# Called automatically by tfp — use directly only if you already
# have a tfplan-referencefile.out and just need to re-convert it.
#
# Usage:
#   tf-save-json
#   tf-save-json tfplan-referencefile.out tfplan-referencefile.json
def tf-save-json [
    plan_bin: path = "tfplan-referencefile.out"
    output:   path = "tfplan-referencefile.json"
] {
    (terraform show -json $plan_bin | save -f $output)
    print $"✓ Saved plan JSON to ($output)"
}


# Find which .tf file and line number a resource is declared in.
# Reads from a JSON plan file produced by tfp or tf-save-json.
# Requires ripgrep (rg) — install with: sudo apt-get install ripgrep
#
# Usage:
#   tf-resource-location tfplan-referencefile.json | table
#   tf-resource-location tfplan-referencefile.json | where actions == ["create"] | table
#   tf-resource-location tfplan-referencefile.json "aws_lb_listener" | table
#   tf-resource-location tfplan-referencefile.json | where file =~ "eventbridge" | table
def tf-resource-location [
    plan_path: path
    filter?:   string = ""
] {
    # open on a .json file auto-parses — no | from json needed
    let plan = (open $plan_path)

    let base = (
        $plan.resource_changes
        | each {|rc|
            {
                address:     $rc.address
                mode:        $rc.mode
                type:        $rc.type
                name:        $rc.name
                actions:     $rc.change.actions
                module_path: ($rc.module_address? | default "")
                file:        ""
                line:        0
            }
        }
    )

    let filtered = if $filter != "" {
        $base | where address =~ $filter
    } else {
        $base
    }

    $filtered
    | each {|rec|
        # String concatenation avoids the interpolation bug where ()
        # inside $"..." would be executed as a subexpression
        let rg_pat = ("^(resource|data)\\s+\"" + $rec.type + "\"\\s+\"" + $rec.name + "\"")

        let rg_lines = (rg -n --no-heading $rg_pat . | lines)
        let hit = if ($rg_lines | is-empty) { null } else { $rg_lines | first }

        if $hit == null {
            $rec
        } else {
            let parts = ($hit | split row ":")
            $rec | merge {file: $parts.0, line: ($parts.1 | into int)}
        }
    }
}


# Show field-by-field before/after diff for every changed resource.
# Reads from a JSON plan file produced by tfp or tf-save-json.
#
# Usage:
#   tf-show-changes tfplan-referencefile.json
#   tf-show-changes tfplan-referencefile.json "aws_lb_listener"
#   tf-show-changes tfplan-referencefile.json "aws_autoscaling_group"
#   tf-show-changes tfplan-referencefile.json | where action == "delete" | table

def tf-show-changes [
  plan_path: path
  filter?: string = ""
] {
  let plan = (open $plan_path)

  # stringify anything (including nothing/null) safely
  let to_s = {|x|
    if $x == null { "" } else { $x | to nuon }
  }

  # normalize terraform before/after into a record (or empty record)
  let normalize_obj = {|x|
    let t = ($x | describe)

    if $t == "nothing" {
      {}
    } else {
      if ($t | str contains "record") {
        $x
      } else {
        { value: $x }
      }
    }
  }

  let results = (
    $plan.resource_changes
    | where {|rc| $rc.change.actions != ["no-op"]}
    | each {|rc|
        let before = (do $normalize_obj ($rc.change.before?))
        let after  = (do $normalize_obj ($rc.change.after?))

        let keys = (
          ($before | columns)
          | append ($after | columns)
          | uniq
          | sort
        )

        let diffs = (
          $keys
          | each {|k|
              let b = ($before | get -o $k)
              let a = ($after  | get -o $k)
              {
                field:   $k
                before:  (do $to_s $b)
                after:   (do $to_s $a)
                changed: ($b != $a)
              }
            }
          | where changed == true
        )

        {
          address: $rc.address
          action:  ($rc.change.actions | str join ",")
          diffs:   $diffs
        }
      }
  )

  if $filter != "" {
    $results | where address =~ $filter
  } else {
    $results
  }
}

def tf-plan-resources [] {
  open tfplan-referencefile.json 
    | get resource_changes 
    | where change.actions != ["no-op"]
    | select address type change.actions
}


# ──────────────────────────────────────────────
# TFOPEN — Open a terraform plan/state JSON file
# ──────────────────────────────────────────────
# Shortcut to avoid typing the long filename every time.
# Returns structured nushell data you can pipe into get/where/select.
#
# Usage:
#   tfopen                                    ← opens tfplan-referencefile.json
#   tfopen my-other-plan.json                 ← opens a different file
#   tfopen | get resource_changes             ← list all resource changes
#   tfopen | get resource_changes             ← then filter from there
#     | where change.actions != ["no-op"]
#     | select address type change.actions
#   tfopen | get resource_changes             ← import candidates only
#     | where "create" in $it.change.actions
#     | select address type
#
# STRUCTURE NOTES (for when you need to modify queries):
#
# Top-level keys in a plan JSON:
#   format_version    - string e.g. "1.2"
#   terraform_version - string
#   variables         - record of variable values used
#   planned_values    - what terraform *intends* the state to look like
#     └ root_module
#       └ resources     - list of planned resource configs
#   resource_changes  - list of per-resource change records ← THIS IS THE KEY ONE
#     Each item has:
#       address         - string e.g. "aws_kms_key.cdp"
#       module_address  - string or null e.g. "module.iam_role_dms_vpc"
#       mode            - "managed" or "data"
#       type            - string e.g. "aws_kms_key"
#       name            - string e.g. "cdp"
#       provider_name   - string e.g. "registry.terraform.io/hashicorp/aws"
#       change          - record:
#         actions       - list of strings e.g. ["create"], ["update"], ["delete"], ["no-op"]
#         before        - record or null (current state; null for "create")
#         after         - record or null (desired state; null for "delete")
#         after_unknown - record of booleans (fields computed after apply)
#   output_changes    - record of output value changes
#   configuration     - the parsed terraform config
#
# Top-level keys in a state JSON (terraform show -json):
#   format_version
#   values
#     └ root_module
#       └ resources     - list of current state resources
#         Each item has:
#           address       - string
#           mode          - "managed" or "data"
#           type          - string
#           name          - string
#           provider_name - string
#           values        - record of current attribute values
#           dependencies  - list of addresses this resource depends on
#       └ child_modules  - list of nested modules (same structure, recursive)
#
# COMMON TYPE PITFALLS:
#   - change.actions is a LIST of strings, not a single string
#     ✓  where "create" in $it.change.actions
#     ✓  where change.actions == ["create"]
#     ✓  where change.actions != ["no-op"]
#     ✗  where change.actions == "create"          ← won't match a list
#   - after_unknown values are booleans, not strings
#   - before/after can be null (null before = new resource, null after = deletion)
#   - module_address can be null for root module resources — use ? accessor
#
def tfopen [
  file: path = "tfplan-referencefile.json"
] {
  open $file
}
