import json

out = []
out.append('#if DEBUG')
out.append('    import Foundation')
out.append('')
out.append('    /// Real GitHub /search/* responses captured with `gh api`')
out.append('    /// (read only, public endpoints), 2026-11-22: one item per')
out.append('    /// scope (profclems/glab repository, cli/cli issue 15126,')
out.append('    /// cli/cli pull request 15152, torvalds user), reduced like')
out.append('    /// the other fixture files (link fields, node_id and')
out.append('    /// unrelated payload keys dropped). Shared by the search')
out.append('    /// adapter tests and the DEBUG UI fixture.')
out.append('    nonisolated enum GitHubSearchFixtures {')
out.append('        static let repositoriesTotalCount = 5002')
out.append('        static let issuesTotalCount = 6755')
out.append('        static let pullRequestsTotalCount = 4841')
out.append('        static let usersTotalCount = 476')
out.append('')
mapping = {
    'issuesJSON': '/tmp/g5_search_issues_red.json',
    'pullRequestsJSON': '/tmp/g5_search_prs_red.json',
    'repositoriesJSON': '/tmp/g5_search_repos_red.json',
    'usersJSON': '/tmp/g5_search_users_red.json',
}
for name, path in mapping.items():
    with open(path) as f:
        body = json.dumps(json.load(f), ensure_ascii=False, indent=None)
    out.append('        static let %sJSON = ##"""' % name)
    out.append('        ' + body)
    out.append('        """##')
    out.append('')
out.append('    }')
out.append('#endif')
path = 'GitMobile/Providers/GitHub/GitHubSearchFixtures.swift'
with open(path, 'w') as f:
    f.write('\n'.join(out) + '\n')
print('written')
