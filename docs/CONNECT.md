# Connect your Claude

One button on the first page. It finds Claude Code, or runs Anthropic's own installer when there is none, checks that Anthropic signed it, and starts `claude auth login`. Anthropic's page opens in the browser and the person signs in there. Skyglide only asks `claude auth status` whether it worked. It never sees, asks for or keeps a password, a code or a token.

What has to stay true, from "Can customers offer Claude Code in their products?" on https://code.claude.com/docs/en/legal-and-compliance (read on 29 December 2026):

- Claude Code is installed and run as Anthropic publishes it. Nothing in it is changed, and no way to sign in is taken away: an own API key works too.
- Every person uses their own account. Skyglide does not pay for, resell or pass on any use of Claude.
- Skyglide says in plain words that it runs Claude Code. It does not use Anthropic's names or logos as its own, and says that Anthropic did not make or endorse it.
- Whoever publishes Skyglide has to have agreed to Anthropic's Commercial Terms of Service.

`SKYGLIDE_SIGN_IN=no scripts/release.sh` builds a copy without the button.
