import os
import sys
import textwrap
from pathlib import Path

ASK_DESCRIPTION = "A question answering agent for the helicopter neovim plugin"
ASK_MAX_STEPS = 10

if len(sys.argv) < 2:
    print("Usage: install_agents <agent>")
    sys.exit(1)

agent = None


filepath = Path(__file__).resolve()
source_dir = filepath.parent.parent

prompt_dir = os.path.join(source_dir, "sections")


# builds the agent prompt and appends to file
def append_prompt(filepath, mode):
    with open(filepath, "a") as dst:
        base_prompt_path = os.path.join(prompt_dir, "helicopter.txt")
        with open(base_prompt_path) as base_file:
            dst.write(base_file.read())

        if mode == "ask":
            ask_prompt_path = os.path.join(prompt_dir, "helicopter_ask.txt")
            with open(ask_prompt_path) as ask_file:
                dst.write(ask_file.read())


# build opencode specific agent files
def setup_opencode():
    target_dir = os.path.join(os.path.expanduser("~/.config/opencode/agents/"))

    ask_filepath = os.path.join(target_dir, "ask.md")

    # ask agent
    with open(ask_filepath, "w+") as ask_file:
        ask_file_header = f"""\
                ---
                description: {ASK_DESCRIPTION}"
                steps: {ASK_MAX_STEPS}
                ---

                """
        ask_file.write(textwrap.dedent(ask_file_header))

    append_prompt(ask_filepath, "ask")


if sys.argv[1] == "opencode":
    setup_opencode()
else:
    print("Usage: install_agents <agent>")
    sys.exit(1)
