// Runs the generated pi-guardrails permission-gate rules as pi-guardrails does:
// new RegExp(pattern) with no flags, tested against the raw command string.
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { test } = require("node:test");

const config = JSON.parse(readFileSync(process.env.GUARDRAILS_RULES, "utf8"));
const rules = config.permissionGate.patterns;
const allowed = config.permissionGate.allowedPatterns;

// pi-guardrails skips the gate for the whole command when any allowed pattern matches.
function isAllowed(command) {
  return allowed.some((rule) => (rule.regex ? new RegExp(rule.pattern).test(command) : command.includes(rule.pattern)));
}

function matchingRules(command) {
  return rules
    .filter((rule) => (rule.regex ? new RegExp(rule.pattern).test(command) : command.includes(rule.pattern)))
    .map((rule) => rule.description);
}

const GRAPHQL = "GitHub GraphQL API call with possible mutation";
const API_MUTATION = "GitHub issue or pull-request API mutation";

const inlineQuery =
  "gh api graphql -f query='{repository(owner:\"o\",name:\"r\"){pullRequest(number:1){reviewThreads(first:20){nodes{isResolved}}}}}'";

const noLongerMatch = {
  "inline read-only GraphQL query": [inlineQuery, GRAPHQL],
  "inline read-only GraphQL query with a jq pipe": [`${inlineQuery} --jq '.data|.repository'`, GRAPHQL],
  "inline read-only GraphQL query with options before graphql": [
    "gh api -H 'X-Test: 1' graphql -f query='{viewer{login}}'",
    GRAPHQL,
  ],
  "inline query with a GraphQL variable and a shell-expanded field": [
    "gh api graphql -f query='query($o: String!){viewer{login}}' -f o=\"$o\"",
    GRAPHQL,
  ],
  "inline query with an expansion inside the text": [
    'gh api graphql -f query="{repository(owner:\\"$o\\",name:\\"r\\"){id}}"',
    GRAPHQL,
  ],
  "explicit GET search": ["gh api --method GET search/issues -f 'q=repo:o/r is:pr'", API_MUTATION],
  "--method=GET search": ["gh api --method=GET search/issues -f 'q=repo:o/r is:pr'", API_MUTATION],
  "-X GET search": ["gh api -X GET repos/o/r/issues -f state=open", API_MUTATION],
  "GET after the endpoint": ["gh api repos/o/r/pulls -f state=open --method GET", API_MUTATION],
};

const stillMatch = {
  "inline mutation loop": [
    'for t in a b; do gh api graphql -f query="mutation{resolveReviewThread(input:{threadId:\\"$t\\"}){thread{id}}}"; done',
    GRAPHQL,
  ],
  "inline named mutation": ["gh api graphql -f query='mutation Resolve($id: ID!) { x }'", GRAPHQL],
  "mutation after a jq pipe": ["gh api graphql --jq '.a|.b' -f query='mutation{x}'", GRAPHQL],
  "mutation text built in an earlier statement": ["q='mutation{x}'; gh api graphql -f query=\"$q\"", GRAPHQL],
  "query from a file with -F": ["gh api graphql -F query=@mutation.graphql", GRAPHQL],
  "query from a file with --field": ["gh api graphql --field query=@mutation.graphql", GRAPHQL],
  "query from a file with --field=": ["gh api graphql --field=query=@mutation.graphql", GRAPHQL],
  "query from stdin": ["gh api graphql -F query=@- < mutation.graphql", GRAPHQL],
  "query file after a jq pipe": ["gh api graphql --jq '.a|.b' -F query=@mutation.graphql", GRAPHQL],
  "query from a shell variable in double quotes": ['gh api graphql -f query="$q"', GRAPHQL],
  "query from a bare shell variable": ["gh api graphql -f query=$q", GRAPHQL],
  "query from a braced shell variable": ['gh api graphql -f query="${q}"', GRAPHQL],
  "query from a command substitution": ['gh api graphql -F query="$(cat x.graphql)"', GRAPHQL],
  "query from a backtick substitution": ["gh api graphql -f query=`cat x.graphql`", GRAPHQL],
  "query from --raw-field and a variable": ["gh api graphql --raw-field query=$Q", GRAPHQL],
  "query from --raw-field= and a variable": ["gh api graphql --raw-field=query=$Q", GRAPHQL],
  "query from --field and a variable": ['gh api graphql --field query="$Q"', GRAPHQL],
  "query from an attached -f and a variable": ["gh api graphql -fquery=$q", GRAPHQL],
  "query variable after a jq pipe": ["gh api graphql --jq '.a|.b' -f query=\"$q\"", GRAPHQL],
  "request body from a file": ["gh api graphql --input body.json", GRAPHQL],
  "request body from stdin": ["cat body.json | gh api graphql --input -", GRAPHQL],
  "explicit POST": ["gh api -X POST repos/o/r/issues/1/comments -f body=x", API_MUTATION],
  "explicit PATCH after the endpoint": ["gh api repos/o/r/pulls/1 -X PATCH -f title=x", API_MUTATION],
  "explicit --method DELETE": ["gh api --method DELETE repos/o/r/issues/comments/1", API_MUTATION],
  "implicit POST from -f": ["gh api repos/o/r/issues/1/comments -f body=x", API_MUTATION],
  "implicit POST from --field": ["gh api repos/o/r/issues/1/comments --field body=x", API_MUTATION],
  "implicit POST from --input": ["gh api repos/o/r/pulls/1/comments --input body.json", API_MUTATION],
  "GET followed by a mutating method": ["gh api -X GET -X POST repos/o/r/issues/1/comments -f body=x", API_MUTATION],
  "GET in an earlier segment only": [
    "gh api --method GET repos/o/r/issues; gh api repos/o/r/issues/1/comments -f body=x",
    API_MUTATION,
  ],
};

for (const [name, [command, rule]] of Object.entries(noLongerMatch)) {
  test(`no longer matches: ${name}`, () => {
    assert.ok(!matchingRules(command).includes(rule), `${rule} still matches: ${command}`);
  });
}

for (const [name, [command, rule]] of Object.entries(stillMatch)) {
  test(`still matches: ${name}`, () => {
    assert.ok(matchingRules(command).includes(rule), `${rule} no longer matches: ${command}`);
  });
}

test("plain read-only gh api calls match no rule", () => {
  for (const command of [
    "gh api repos/o/r/pulls/1 --jq .updated_at",
    "gh api --paginate repos/o/r/issues/1/comments --jq '.[]|.id'",
    "gh api user --jq .login",
    "gh pr view 1 -R o/r --json state",
  ]) {
    assert.deepEqual(matchingRules(command), [], command);
  }
});

test("recursive deletes of scratch paths under /tmp skip the gate", () => {
  for (const command of [
    "rm -rf /tmp/sr-scan",
    "rm -fr /tmp/pi-review/out",
    "rm -r -f /private/tmp/pi-addon-trial.7j8TNi",
    "rm --recursive --force -- /tmp/a /tmp/b.c",
    "rm -rfv /tmp/calmeet-test",
    "  rm -rf /tmp/x  ",
  ]) {
    assert.ok(isAllowed(command), command);
  }
});

test("other recursive deletes still need confirmation", () => {
  for (const command of [
    "rm -rf /tmp",
    "rm -rf /tmp/",
    "rm -rf /tmp/*",
    "rm -rf /tmp/link/",
    "rm -rf /tmp/..",
    "rm -rf /tmp/x/../../etc",
    "rm -rf /tmp/x/.",
    "rm -rf /tmp/x ~/dev",
    "rm -rf /tmp/x /",
    "rm -rf tmp/x",
    "rm -rf /tmpfoo",
    "rm -rf /var/tmp/x",
    'rm -rf "$TMPDIR"/x',
    "rm -rf /tmp/$x",
    "rm -rf /tmp/x && ls /tmp/x",
    "rm -rf /tmp/x; sudo ls",
    "rm -rf /tmp/x\nsudo ls",
    "rm -rf /tmp/x | tee log",
    "rm -rf /tmp/x $(echo /)",
    "echo hi; rm -rf /tmp/x",
    "sudo rm -rf /tmp/x",
    "rm -rf /tmp/x 2>/dev/null",
  ]) {
    assert.ok(!isAllowed(command), command);
  }
});

const destructiveGit = {
  "Git force-push or remote ref deletion": [
    "git push --force origin main",
    "git push -f",
    "git push -uf origin x",
    "git push --force-with-lease",
    "git push --force-with-lease=main:abc origin main",
    "git -C ~/dev/repo push origin +main",
    "git push origin :old-branch",
    "git push --delete origin old-branch",
    "git push -d origin old-branch",
    "git push --mirror",
    "cd repo && git push --force",
  ],
  "Git hard reset": ["git reset --hard", "git reset --hard origin/main", "git -C repo reset --hard HEAD~1"],
  "Git clean that deletes files": ["git clean -fd", "git clean -xdf", "git clean --force", "git clean -f;"],
  "Git branch force delete": [
    "git branch -D feature",
    "git branch -d -f feature",
    "git branch -df feature",
    "git branch --delete --force feature",
  ],
  "Git stash drop or clear": ["git stash drop", "git stash drop stash@{1}", "git stash clear"],
  "Git worktree force removal": ["git worktree remove --force ../wt", "git worktree remove -f ../wt"],
  "Worktrunk force flag": [
    "wt remove --force ../x",
    "wt remove -D feat/x",
    "wt -C ~/dev/repo remove --force-delete feat/x",
    "wt switch --clobber feat/x",
    "wt remove -f",
  ],
};

for (const [rule, commands] of Object.entries(destructiveGit)) {
  test(`gates: ${rule}`, () => {
    for (const command of commands) {
      assert.ok(matchingRules(command).includes(rule), command);
    }
  });
}

const WRAPPED_RM = "recursive force delete through a wrapper";
const wrapped = {
  "Git force-push or remote ref deletion": ['bash -c "git push --force"', "zsh -lc 'git push -f origin main'"],
  "Git hard reset": ["sh -c 'git reset --hard'", 'eval "git reset --hard HEAD~1"'],
  "Git branch force delete": ["bash -c 'git branch -D old'"],
  "Worktrunk force flag": ["bash -c 'wt remove --force ../x'"],
  [WRAPPED_RM]: [
    "bash -c 'rm -rf build'",
    'sh -c "rm -r -f build"',
    "ls | xargs rm -rf",
    "xargs -0 rm --recursive --force < list",
    "find . -name node_modules -exec rm -rf {} +",
    "find . -type d -execdir rm -fr {} ;",
    "timeout 10 rm -rf build",
    "env FOO=1 rm -rf build",
    "nohup rm -rf build",
  ],
  "find -delete": ["find . -name '*.tmp' -delete", "find /tmp/x -type f -delete -print"],
};

for (const [rule, commands] of Object.entries(wrapped)) {
  test(`gates wrapped: ${rule}`, () => {
    for (const command of commands) {
      assert.ok(matchingRules(command).includes(rule), command);
    }
  });
}

test("quoted text and plain wrappers are not gated", () => {
  for (const command of [
    "rg 'git reset --hard' docs",
    "rg -n 'rm -rf' docs",
    "bash -c 'git push'",
    "bash -c 'echo rm -rf is gated'",
    "ls | xargs rm -r",
    "xargs rm -f < list",
    "find . -name x -print",
    "find . -name x -exec rm {} +",
    "timeout 10 rm -r /tmp/x",
    "timeout 30 nix build --no-link .#x",
    "env | sort",
  ]) {
    // pi-guardrails skips its built-in "rm -rf" keyword for cleanly parsed commands.
    assert.deepEqual(matchingRules(command).filter((rule) => rule !== "recursive force delete"), [], command);
  }
});

test("everyday Git and Worktrunk commands are not gated", () => {
  for (const command of [
    "git push",
    "git push -u origin feat/x",
    "git push origin HEAD:main",
    "git push --dry-run origin main",
    "git reset --soft HEAD~1",
    "git reset HEAD file",
    "git clean -n",
    "git branch -d merged",
    "git branch --list 'fix/*' -v",
    "git branch --format='%(refname)' --sort=-committerdate",
    "git stash list",
    "git stash pop",
    "git worktree remove ../wt",
    "git restore --source=HEAD --worktree -- flake.lock",
    "git checkout -- file",
    "git commit -m 'feat: x' && git push",
    "git log --format='%an <%ae>' -1",
    "git-readonly log --oneline -3",
    "rg 'git reset --hard' docs",
    "wt list --format=json",
    "wt remove --foreground --format=json ../x",
    "wt -C ~/dev/repo step push --format=json main",
    "wt merge --no-commit --no-rebase --no-remove --format=json main",
  ]) {
    assert.deepEqual(matchingRules(command), [], command);
  }
});

const infraConfig = JSON.parse(readFileSync(process.env.GUARDRAILS_RULES_INFRA, "utf8"));
const infraRules = infraConfig.permissionGate.patterns;
function matchingInfraRules(command) {
  return infraRules
    .filter((rule) => (rule.regex ? new RegExp(rule.pattern).test(command) : command.includes(rule.pattern)))
    .map((rule) => rule.description);
}

const infraChanges = {
  "Kubernetes change": [
    "kubectl --context $CTX apply -f -",
    "kubectl --request-timeout=30s --context dev-cluster -n default delete configmap x",
    "kubectl -n default create configmap x --from-file=check.py",
    "kubectl scale deploy/x --replicas=0",
    "kubectl rollout restart deploy/x",
    "kubectl apply --dry-run=none -f x.yaml",
    "cat x.yaml | kubectl apply -f -",
  ],
  "Terraform state change": [
    "terraform apply",
    "terraform -chdir=/abs/path apply plan.out",
    "terraform destroy -target=x",
    "tofu state rm module.x",
    "terraform force-unlock 123",
  ],
  "Helm release change": ["helm upgrade --install x chart", "helm uninstall x", "helm rollback x 3"],
  "AWS change": [
    "aws s3 rm s3://b/k",
    "aws s3 rm --recursive s3://b/p",
    "aws --profile p s3 cp ./f s3://b/k",
    "aws s3 cp --recursive s3://a s3://b",
    "aws s3 sync ./dir s3://b/p",
    "aws iam put-role-policy --role-name r",
    "aws ec2 terminate-instances --instance-ids i-1",
    "aws lambda invoke --function-name f out.json",
    "aws eks update-kubeconfig --name c --profile p",
    "aws eks update-kubeconfig --name c --kubeconfig /tmp/k; aws eks delete-cluster --name c",
    "aws eks update-cluster-config --name c --kubeconfig /tmp/k",
  ],
  "Cloud Storage change": ["gsutil -m rm gs://b/p/**", "gsutil cp ./f gs://b/k", "gsutil iam ch user:x gs://b"],
  "Google Cloud change": [
    "gcloud transfer jobs run transferJobs/123",
    "gcloud storage rm gs://b/k",
    "gcloud storage cp ./f gs://b/k",
    "gcloud projects add-iam-policy-binding p --member=x --role=y",
    "gcloud container clusters resize c --num-nodes=0",
    "gcloud run deploy svc --image=x",
    "gcloud services enable storage.googleapis.com",
  ],
};

for (const [rule, commands] of Object.entries(infraChanges)) {
  test(`infra gate: ${rule}`, () => {
    for (const command of commands) {
      assert.ok(matchingInfraRules(command).includes(rule), command);
      assert.ok(!matchingRules(command).includes(rule), `off by default: ${command}`);
    }
  });
}

test("infra reads and dry runs are not gated", () => {
  for (const command of [
    "kubectl --context $CTX apply --dry-run=server -f -",
    "kubectl -n default create configmap x --from-file=check.py --dry-run=server -o name",
    "kubectl get pods -l run=x -o wide",
    "kubectl logs job/x | grep delete",
    "kubectl auth can-i create pods",
    "kubectl describe deploy x",
    "terraform plan -destroy -out=p",
    "terraform -chdir=/abs/path plan",
    "terraform state list",
    "helm upgrade --install x chart --dry-run",
    "helm list -A",
    "aws sts get-caller-identity",
    "aws sso login --sso-session example",
    "aws s3 ls s3://b/",
    "aws s3 cp s3://b/k -",
    "aws s3 cp s3://b/k ./local",
    "aws s3 sync s3://b/prefix ./dir",
    "aws s3 rm s3://b/k --dryrun",
    "aws s3api list-objects-v2 --bucket b",
    "aws eks update-kubeconfig --name c --profile p --kubeconfig /tmp/t/eks-prod",
    "timeout 60 aws --profile p eks update-kubeconfig --name c --kubeconfig=$K",
    "gsutil ls gs://b",
    "gsutil cp gs://b/k ./local",
    "gcloud storage ls gs://b",
    "gcloud storage cp gs://b/k -",
    "gcloud transfer jobs describe transferJobs/1",
    "gcloud transfer operations list --job-names=x",
    "gcloud run services describe svc",
    "gcloud auth login",
    "gcloud config set project p",
  ]) {
    assert.deepEqual(matchingInfraRules(command), [], command);
  }
});

test("unrelated rules are unchanged", () => {
  assert.ok(matchingRules("sudo ls").includes("superuser command"));
  assert.ok(matchingRules("rm -rf build").includes("recursive force delete"));
  assert.ok(matchingRules("gh issue close 1").includes("GitHub issue command outside read-only allow-list"));
  assert.ok(matchingRules("gh pr merge 1").includes("GitHub pull-request command outside read-only allow-list"));
  assert.deepEqual(matchingRules("gh issue list"), []);
  assert.deepEqual(matchingRules("gh pr view 1"), []);
});

const ACLI = "Atlassian CLI command outside read-only allow-list";

test("Atlassian CLI writes are gated", () => {
  for (const command of [
    "acli jira workitem link delete --id 213114 --yes",
    "/etc/profiles/per-user/u/bin/acli jira workitem link delete --id 1 --yes",
    "acli jira workitem create --summary 'view the list' --project PROJ",
    "acli jira workitem edit --key PROJ-1 --summary x",
    "acli jira workitem transition --key PROJ-1 --status Done",
    "acli jira workitem comment create --key PROJ-1 --body 'list it'",
    "acli jira workitem link create --out PROJ-1 --in PROJ-2 --type Blocks",
    "acli jira sprint update --id 1 --name x",
    "acli jira auth login --web",
    "acli jira workitem delete PROJ-1",
    "acli jira workitem search --jql 'x' | xargs -n1 acli jira workitem delete --key",
    "timeout 60 acli jira workitem link delete --id 1 --yes </dev/null",
    "acli rovodev run",
  ]) {
    assert.ok(matchingRules(command).includes(ACLI), command);
  }
});

test("Atlassian CLI reads and help are not gated", () => {
  for (const command of [
    "acli jira auth status",
    "acli jira workitem view PROJ-1 --json",
    "acli jira workitem search --jql 'project = PROJ AND status = Done' --json",
    "acli jira workitem link list --key PROJ-1 --json",
    "acli jira workitem link type",
    "acli jira board list-sprints --id 1",
    "acli jira filter get-columns --id 1",
    "acli jira workitem comment visibility --group",
    "acli jira workitem link delete --help",
    "acli --version",
    "timeout 30 acli jira auth status </dev/null",
    "acli jira workitem link list --key PROJ-1 | grep delete",
    "grep -n acli notes.md",
  ]) {
    assert.ok(!matchingRules(command).includes(ACLI), command);
  }
});

// The generated config has no `version`, so pi-guardrails' v0 migration sets
// `regex: true` on every pattern that lacks a `regex` key. A plain keyword
// then becomes a substring regex and skips the structural matcher, so
// `grep "sudo" f` would be gated like `sudo ls`.
test("every pattern sets regex explicitly", () => {
  for (const rule of [...rules, ...allowed]) {
    assert.equal(typeof rule.regex, "boolean", rule.pattern);
  }
  const sudo = rules.find((rule) => rule.pattern === "sudo");
  assert.equal(sudo.regex, false);
});

const PRIVILEGED = "privileged command through a wrapper or shell string";

test("sudo through a wrapper or shell string is gated", () => {
  for (const command of [
    'bash -c "sudo ls"',
    "sh -c 'doas reboot'",
    "eval 'sudo id'",
    "xargs sudo rm < files",
    "xargs -n 1 sudo kill",
    "env FOO=1 sudo ls",
    "timeout 5s sudo ls",
    "find . -exec sudo chown u {} +",
    "nohup pkexec foo",
  ]) {
    assert.ok(matchingRules(command).includes(PRIVILEGED), command);
  }
});

test("searching for sudo is not gated by the wrapper rule", () => {
  for (const command of [
    'grep -n -i "sudo\\|account" f',
    "xargs grep -l sudo",
    "env | grep sudo",
    'rg "sh -c sudo" .',
    "echo nosudo",
  ]) {
    assert.ok(!matchingRules(command).includes(PRIVILEGED), command);
  }
});
