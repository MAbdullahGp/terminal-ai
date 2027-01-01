# Terminal AI

Ask one question from the Ubuntu terminal and get the answer as plain text.

```bash
ai "Explain fork() in Roman Urdu with a small C example"
```

## Install

You need Bash and Python 3. Use Git to clone this repository, or download just `install.sh`. The installer uses your home directory and the Python standard library. It requires no root access, packages from pip, or API key.

Replace `YOUR_USERNAME` with the GitHub account that hosts this repository.

```bash
git clone https://github.com/YOUR_USERNAME/terminal-ai.git
source ./terminal-ai/install.sh
ai --help
```

If you have already opened the folder containing the installer, run `source ./install.sh`. This makes the command available in the current Bash session and in new terminals. Running `bash install.sh` also works. In that case, open a new Bash terminal to use it.

## Ask a question

```bash
ai "How can I check available RAM on Ubuntu?"
ai "Explain deadlock in two sentences"
ai 'What does echo "$HOME" print?'
```

Each call starts a fresh question. Use single quotes around prompts containing dollar signs, backticks, or other shell syntax. The client prints the model's reply. It never executes it.

## What the installer changes

- Saves the command in `~/.local/share/terminal-ai/ai.bash`.
- Adds one line to `~/.bashrc` to load it. Running the installer again refreshes the command without adding another line.
- Leaves the clone independent of the installation. You can delete the clone afterwards.

The command uses the Bash function name `ai`. If you previously added an `ai` function to your startup file, the new definition takes precedence while this installation is active. Rename any conflicting alias first.

## Connection and privacy

The client sends your prompt over HTTPS to [OVHcloud AI Endpoints](https://docs.ovhcloud.com/en/guides/public-cloud/ai-machine-learning/ai-endpoints-capabilities) using anonymous access and the model `Qwen3.8-27B`. Model availability and rate limits can change. If you hit the limit, wait a minute and retry. People on the same network may share a public IP address.

The client keeps no conversation log. Bash may save commands in its history. Avoid passwords, tokens, and private data in your questions.

## Remove

From the folder containing the installer, run the following command and open a new Bash terminal.

```bash
bash install.sh --uninstall
```

The uninstaller removes the managed copy and its startup line. It leaves any earlier manually installed function in place.
