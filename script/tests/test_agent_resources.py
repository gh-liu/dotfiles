"""Executable lint and contract tests for agent instructions, skills, prompts, and Pi extensions."""

from __future__ import annotations

import json
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
AGENTS_MD = ROOT / "xdg_config/agents/AGENTS.md"
AGENTS_README = ROOT / "xdg_config/agents/README.md"
SKILLS_DIR = ROOT / "agents/skills"
OPTIONAL_SKILLS_DIR = ROOT / "xdg_config/agents/optional-skills"
PROMPTS_DOC = ROOT / "xdg_config/pi/agent/prompts.md"
PROMPTS_DIR = ROOT / "xdg_config/pi/agent/prompts"
EXTENSIONS_DIR = ROOT / "xdg_config/pi/agent/extensions"
AGYPROMPTS = ROOT / "xdg_config/bin/agyprompts"
SKILLSU = ROOT / "xdg_config/bin/skillsu"

VALID_KINDS = {"strategy", "tactic", "practice"}
VALID_EXPOSURES = {"codemode", "direct", "deferred", "model-only"}
BANNED_SLOGANS = ("keep it concise", "reason from first principles")


def parse_frontmatter(text: str) -> tuple[dict[str, object], str]:
    """Parse flat YAML frontmatter with optional 2-space nested mapping (e.g. metadata)."""
    opening, sep, rest = text.partition("\n")
    frontmatter, closing, body = rest.partition("\n---\n")
    if opening != "---" or not sep or not closing:
        raise ValueError("missing frontmatter delimiters")

    fields: dict[str, object] = {}
    nested_key: str | None = None
    for raw in frontmatter.splitlines():
        if not raw.strip():
            continue
        if raw.startswith("  "):
            if nested_key is None:
                raise ValueError(f"unexpected indented frontmatter line: {raw}")
            sub_k, sub_sep, sub_v = raw.strip().partition(": ")
            if not sub_sep or not sub_v.strip():
                raise ValueError(f"invalid nested frontmatter line: {raw}")
            nested = fields[nested_key]
            assert isinstance(nested, dict)
            if sub_k in nested:
                raise ValueError(f"duplicate nested key: {nested_key}.{sub_k}")
            nested[sub_k] = sub_v.strip()
            continue

        nested_key = None
        if raw.endswith(":"):
            key = raw[:-1].strip()
            if not key or key in fields:
                raise ValueError(f"invalid or duplicate mapping key: {raw}")
            fields[key] = {}
            nested_key = key
            continue

        key, colon, value = raw.partition(": ")
        if not colon or key in fields or not value.strip():
            raise ValueError(f"invalid or duplicate frontmatter field: {raw}")
        if value.strip() in {"|", ">", "|-", ">-", "|+", ">+"}:
            raise ValueError(f"multiline YAML block scalar is disallowed: {raw}")
        fields[key] = value.strip()

    return fields, body.strip()


def names_skill(description: str, name: str) -> bool:
    identifier = re.escape(name)
    if "-" in name:
        return bool(re.search(rf"\b{identifier}\b", description))
    # A single-word identifier can also be ordinary English in a trigger.
    return bool(re.search(rf"`{identifier}`|\${identifier}\b|\b{identifier} skill\b|\bskills/{identifier}\b", description, re.I))


class AgentsLayoutTests(unittest.TestCase):
    def test_root_agents_content_and_wiring(self) -> None:
        self.assertTrue(AGENTS_MD.is_file(), "xdg_config/agents/AGENTS.md must exist")
        self.assertTrue(AGENTS_MD.read_text(encoding="utf-8").strip(), "AGENTS.md must not be empty")
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp).resolve()
            source = AGENTS_MD.resolve()
            stub_bin = home / "bin"
            stub_bin.mkdir()
            skills_stub = stub_bin / "skills"
            skills_stub.write_text(
                "#!/bin/sh\n"
                "case \"$1\" in\n"
                "add)\n"
                "  name=\"\"\n"
                "  while [ $# -gt 0 ]; do\n"
                "    [ \"$1\" = \"--skill\" ] && { name=$2; shift 2; continue; }\n"
                "    shift\n"
                "  done\n"
                "  mkdir -p \"$HOME/.agents/skills/$name\"\n"
                "  printf '#!/bin/sh\\n' > \"$HOME/.agents/skills/$name/SKILL.md\"\n"
                "  printf '[{\\\"name\\\":\\\"%s\\\",\\\"status\\\":\\\"installed\\\"}]\\n' \"$name\"\n"
                "  ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            skills_stub.chmod(0o755)
            subprocess.run(
                ["make", "-f", str(ROOT / "Makefile"), "agent"],
                cwd=ROOT,
                env={"HOME": str(home), "PATH": f"{stub_bin}:/usr/bin:/bin"},
                check=True,
                stdout=subprocess.PIPE,
            )
            for target in (
                home / ".config/AGENT.md",
                home / ".codex/AGENTS.md",
                ROOT / "xdg_config/amp/AGENTS.md",
                ROOT / "xdg_config/pi/agent/AGENTS.md",
                home / ".gemini/config/AGENTS.md",
            ):
                with self.subTest(target=target):
                    self.assertTrue(target.is_symlink())
                    self.assertEqual(target.resolve(strict=True), source)


class SkillContractTests(unittest.TestCase):
    def test_routing_references_distinguish_names_from_prose(self) -> None:
        self.assertFalse(names_skill("Use when testing the model", "testing"))
        for reference in ("the testing skill", "`testing`", "$testing", "skills/testing/SKILL.md"):
            with self.subTest(reference=reference):
                self.assertTrue(names_skill(reference, "testing"))
        self.assertTrue(names_skill("hand off to code-review", "code-review"))

    def test_all_present_skills_obey_spec_and_density_rules(self) -> None:
        if not SKILLS_DIR.is_dir():
            return
        skill_dirs = sorted(p for p in SKILLS_DIR.iterdir() if p.is_dir())
        all_names = [d.name for d in skill_dirs]

        for skill_dir in skill_dirs:
            with self.subTest(skill=skill_dir.name):
                skill_file = skill_dir / "SKILL.md"
                self.assertTrue(skill_file.is_file(), f"missing SKILL.md in {skill_dir}")
                raw = skill_file.read_text(encoding="utf-8")
                lines = raw.splitlines()
                fields, body = parse_frontmatter(raw)

                name = fields.get("name")
                self.assertEqual(name, skill_dir.name)
                assert isinstance(name, str)
                self.assertRegex(name, r"^[a-z0-9]+(-[a-z0-9]+)*$")
                self.assertLessEqual(len(name), 64)

                desc = fields.get("description")
                self.assertIsInstance(desc, str)
                assert isinstance(desc, str)
                self.assertLessEqual(len(desc), 1024)
                self.assertRegex(desc, r"\bUse when \S", "describe when the skill applies")
                for other in all_names:
                    if other != name:
                        self.assertFalse(
                            names_skill(desc, other),
                            f"{name} description must not name sibling skill {other!r}",
                        )

                metadata = fields.get("metadata")
                self.assertIsInstance(metadata, dict)
                assert isinstance(metadata, dict)
                self.assertIn(metadata.get("kind"), VALID_KINDS)

                self.assertNotRegex(body, r"(?m)^---\s*$", f"{name} contains decorative horizontal rule")
                self.assertNotRegex(body, r"(?m)^##\s+References\b", f"{name} must use single-line References: footer")

                body_lines = body.splitlines()
                ref_indices = [i for i, l in enumerate(body_lines) if l.startswith("References:")]
                if ref_indices:
                    self.assertEqual(ref_indices, [len(body_lines) - 1], f"{name} References: must be final line")

                linked_paths: set[Path] = set()
                for rel_target in re.findall(r"\[[^\]]+\]\(([^)]+)\)", body):
                    if re.match(r"^[a-z]+://", rel_target) or rel_target.startswith("#"):
                        continue
                    target_path = (skill_dir / rel_target.split("#", 1)[0]).resolve()
                    self.assertTrue(target_path.exists(), f"{name} broken relative link: {rel_target}")
                    linked_paths.add(target_path)

                refs_dir = skill_dir / "references"
                if refs_dir.is_dir():
                    for ref_file in sorted(refs_dir.glob("*.md")):
                        self.assertIn(
                            ref_file.resolve(),
                            linked_paths,
                            f"{name} reference {ref_file.name} must be linked from SKILL.md",
                        )

    def test_agents_readme_skill_inventory_matches_directory(self) -> None:
        readme = AGENTS_README.read_text(encoding="utf-8")
        section_match = re.search(r"^## (?:\d+\. )?自建 Skills 清单$(.*?)(?=^## |\Z)", readme, flags=re.M | re.S)
        self.assertIsNotNone(section_match, "missing skill inventory in xdg_config/agents/README.md")
        assert section_match is not None
        documented_list = re.findall(r"`([a-z0-9]+(?:-[a-z0-9]+)*)`（", section_match.group(1))
        self.assertTrue(documented_list, "parsed zero skills from xdg_config/agents/README.md inventory")
        self.assertEqual(len(documented_list), len(set(documented_list)), "duplicate skill in agents/README.md")
        actual = {p.name for p in SKILLS_DIR.iterdir() if p.is_dir()}
        self.assertEqual(set(documented_list), actual)

    def test_optional_skills_do_not_collide_with_default_skills(self) -> None:
        if not OPTIONAL_SKILLS_DIR.is_dir():
            return
        default_names = {p.name for p in SKILLS_DIR.iterdir() if p.is_dir()}
        optional_dirs = sorted(p for p in OPTIONAL_SKILLS_DIR.iterdir() if p.is_dir())
        optional_names = {p.name for p in optional_dirs}
        self.assertTrue(
            default_names.isdisjoint(optional_names),
            f"duplicate skill in default and optional dirs: {default_names & optional_names}",
        )
        for skill_dir in optional_dirs:
            with self.subTest(optional_skill=skill_dir.name):
                skill_file = skill_dir / "SKILL.md"
                self.assertTrue(skill_file.is_file())
                fields, body = parse_frontmatter(skill_file.read_text(encoding="utf-8"))
                self.assertEqual(fields.get("name"), skill_dir.name)
                for rel_target in re.findall(r"\[[^\]]+\]\(([^)]+)\)", body):
                    if re.match(r"^[a-z]+://", rel_target) or rel_target.startswith("#"):
                        continue
                    target_path = (skill_dir / rel_target.split("#", 1)[0]).resolve()
                    self.assertTrue(target_path.exists(), f"{skill_dir.name} broken relative link: {rel_target}")

    def test_skillsu_local_only_syncs_default_skills_and_references(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp).resolve()
            xdg_data = home / ".local/share"
            env = {"HOME": str(home), "XDG_DATA_HOME": str(xdg_data), "PATH": "/usr/bin:/bin"}
            subprocess.run([str(SKILLSU), "--local-only"], cwd=ROOT, env=env, check=True, stdout=subprocess.PIPE)
            installed_dir = home / ".agents/skills"
            expected_names = {p.name for p in SKILLS_DIR.iterdir() if p.is_dir()}
            installed_names = {p.name for p in installed_dir.iterdir()}
            self.assertEqual(installed_names, expected_names)
            for src in SKILLS_DIR.iterdir():
                if not src.is_dir():
                    continue
                refs = src / "references"
                if refs.is_dir():
                    for ref in refs.glob("*.md"):
                        self.assertTrue((installed_dir / src.name / "references" / ref.name).is_file())
            subprocess.run([str(SKILLSU), "--local-only"], cwd=ROOT, env=env, check=True, stdout=subprocess.PIPE)


class PromptContractTests(unittest.TestCase):
    def assert_prompt_sections(self, body: str) -> None:
        sections = re.split(r"^(Strategy:$|Output:$|Boundary: |Continuation: )", body, flags=re.M)
        self.assertEqual(sections[1::2], ["Strategy:", "Output:", "Boundary: "])
        self.assertTrue(all(part.strip() for part in sections[::2]), "empty prompt section")
        boundary = sections[-1].rstrip()
        self.assertRegex(boundary, r"^\S[^\n]*$", "Boundary must fit on its labeled line")

    def test_rejects_incomplete_or_misordered_task_rules(self) -> None:
        prefix = "Review: target\n\nStrategy:\n- Inspect.\n\nOutput:\n- Findings.\n\n"
        self.assert_prompt_sections(prefix + "Boundary: Read only.")
        for ending in (
            "",
            "Boundary: ",
            "Boundary: Read only.\nSecond line.",
            "Boundary: Read only.\nStrategy:\n- Inspect.",
            "Boundary: Read only.\nBoundary: Edit.",
            "Continuation: Stop.\nBoundary: Read only.",
            "Boundary: Read only.\n\nContinuation: Proceed.",
        ):
            with self.subTest(ending=ending), self.assertRaises(AssertionError):
                self.assert_prompt_sections(prefix + ending)

    def test_no_readme_in_prompts_dir(self) -> None:
        self.assertFalse((PROMPTS_DIR / "README.md").exists(), "prompts/README.md would register as /README")

    def test_prompt_inventory_matches_directory(self) -> None:
        doc = PROMPTS_DOC.read_text(encoding="utf-8")
        links = re.findall(r"^\|[^|]+\|\s*\[`/([a-z]+)`\]\(([^)]+)\)", doc, flags=re.M)
        self.assertTrue(links, "missing prompt table in prompts.md")
        documented_list = [name for name, _ in links]
        self.assertEqual(len(documented_list), len(set(documented_list)), "duplicate prompt in prompts.md")
        for name, link in links:
            self.assertEqual(PROMPTS_DOC.parent / link, PROMPTS_DIR / f"{name}.md")
        actual = {p.stem for p in PROMPTS_DIR.glob("*.md")}
        self.assertEqual(set(documented_list), actual)

    def test_registered_prompts_structure_and_agyprompts_sync(self) -> None:
        templates = sorted(PROMPTS_DIR.glob("*.md"))
        self.assertTrue(templates, "expected at least one prompt template")
        prompt_names = {p.stem for p in templates}
        default_skill_names = {p.name for p in SKILLS_DIR.iterdir() if p.is_dir()}
        rendered_command_names = {"implementation-plan" if n == "plan" else n for n in prompt_names}
        self.assertTrue(
            rendered_command_names.isdisjoint(default_skill_names),
            f"command names collide with default skills: {rendered_command_names & default_skill_names}",
        )

        with tempfile.TemporaryDirectory() as tmp:
            dst = Path(tmp)
            unrelated = dst / "custom-local"
            unrelated.mkdir()
            (unrelated / "SKILL.md").write_text("unrelated\n", encoding="utf-8")

            stale = dst / "obsolete"
            stale.mkdir()
            (stale / "SKILL.md").write_text(
                "---\nname: obsolete\ndescription: old\n---\n\n<!-- synced-from: pi/agent/prompts/obsolete.md -->\n\nold\n",
                encoding="utf-8",
            )

            dry = subprocess.run(
                [str(AGYPROMPTS), "--src", str(PROMPTS_DIR), "--dst", str(dst), "--dry-run"],
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertIn("[dry-run] synced:", dry.stdout)
            self.assertIn("[dry-run] removed: obsolete", dry.stdout)
            self.assertTrue(stale.exists(), "--dry-run must not mutate destination")

            res = subprocess.run(
                [str(AGYPROMPTS), "--src", str(PROMPTS_DIR), "--dst", str(dst)],
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertIn("removed: obsolete", res.stdout)
            self.assertFalse(stale.exists(), "stale managed skill must be removed")
            self.assertEqual((unrelated / "SKILL.md").read_text(encoding="utf-8"), "unrelated\n")

            second = subprocess.run(
                [str(AGYPROMPTS), "--src", str(PROMPTS_DIR), "--dst", str(dst)],
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertEqual(second.stdout.strip(), "up to date")

            for template in templates:
                with self.subTest(template=template.name):
                    name = template.stem
                    self.assertRegex(name, r"^[a-z]+$")
                    fields, body = parse_frontmatter(template.read_text(encoding="utf-8"))
                    self.assertEqual(set(fields.keys()), {"description", "argument-hint"})
                    self.assertRegex(str(fields["argument-hint"]), r'^"\[.+\]"$')
                    self.assertRegex(
                        body.splitlines()[0],
                        rf"^{name.capitalize()}(?: [^:]+)?: \$\{{@:-[^}}]+\}}$",
                    )

                    self.assert_prompt_sections(body)

                    lower_body = body.lower()
                    for slogan in BANNED_SLOGANS:
                        self.assertNotIn(slogan, lower_body)
                    for other in prompt_names:
                        self.assertNotRegex(
                            body,
                            rf"(?<![\w/])/{re.escape(other)}\b",
                            f"{name}.md must not hardcode /{other}",
                        )
                    for skill_name in default_skill_names:
                        self.assertFalse(
                            names_skill(body, skill_name),
                            f"{name}.md must stay decoupled and not name skill {skill_name!r}",
                        )

                    output_name = "implementation-plan" if name == "plan" else name
                    rendered_path = dst / output_name / "SKILL.md"
                    rendered_text = rendered_path.read_text(encoding="utf-8")
                    rendered_meta, rendered_body = parse_frontmatter(rendered_text)
                    self.assertEqual(
                        rendered_meta,
                        {
                            "name": output_name,
                            "description": fields["description"],
                            "disable-model-invocation": "true",
                        },
                    )
                    target, task_rules = body.split("\n", 1)
                    action, default = target.split(": ${@:-", 1)
                    expected_target = f"{action}: the user's target if provided, otherwise {default.removesuffix('}')}"
                    marker = f"<!-- synced-from: pi/agent/prompts/{name}.md -->"
                    self.assertEqual(rendered_body, f"{marker}\n\n{expected_target}\n{task_rules}")
                    self.assertNotIn("${@:-", rendered_body)

    def test_agyprompts_missing_src_fails_without_creating_dst(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            missing_src = Path(tmp) / "does-not-exist"
            dst = Path(tmp) / "out"
            res = subprocess.run(
                [str(AGYPROMPTS), "--src", str(missing_src), "--dst", str(dst)],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(res.returncode, 0)
            self.assertFalse(dst.exists())


class ExtensionContractTests(unittest.TestCase):
    def test_extension_packages_are_consistent_and_tool_metadata_is_valid(self) -> None:
        packages = sorted(p for p in EXTENSIONS_DIR.iterdir() if p.is_dir() and (p / "package.json").is_file())
        self.assertTrue(packages)

        pinned_pi_versions: dict[str, set[str]] = {}
        for ext_dir in packages:
            with self.subTest(extension=ext_dir.name):
                pkg = json.loads((ext_dir / "package.json").read_text(encoding="utf-8"))
                self.assertTrue((ext_dir / "tsconfig.json").is_file())
                self.assertIn("test", pkg.get("scripts", {}))

                for section in ("dependencies", "devDependencies"):
                    for dep, ver in pkg.get(section, {}).items():
                        if dep.startswith("@earendil-works/pi-"):
                            pinned_pi_versions.setdefault(dep, set()).add(ver)

                ts_files = [
                    p
                    for p in ext_dir.rglob("*.ts")
                    if "node_modules" not in p.parts and not p.name.endswith(".test.ts")
                ]
                combined = "\n".join(p.read_text(encoding="utf-8") for p in ts_files)

                for ts_file in ts_files:
                    src = ts_file.read_text(encoding="utf-8")
                    for rel_md in re.findall(r'new URL\("([^"]+\.md)",\s*import\.meta\.url\)', src):
                        resolved = (ts_file.parent / rel_md).resolve()
                        self.assertTrue(resolved.is_file(), f"{ts_file} references missing doc {rel_md}")

                tool_regs = re.findall(r"\bregisterTool\(", combined)
                if tool_regs:
                    exposures = re.findall(r'exposure:\s*"([^"]+)"', combined)
                    self.assertEqual(
                        len(exposures),
                        len(tool_regs),
                        f"{ext_dir.name}: every registered tool must declare explicit exposure",
                    )
                    for exp in exposures:
                        self.assertIn(exp, VALID_EXPOSURES)

        all_versions = {v for versions in pinned_pi_versions.values() for v in versions}
        self.assertEqual(
            len(all_versions),
            1,
            f"Pi extension devDependencies drifted across packages: {pinned_pi_versions}",
        )


if __name__ == "__main__":
    unittest.main()
