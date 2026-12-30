import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export type RoleName = "subagent" | "scout" | "oracle";
type BadgeName = "Blind" | "Read-only" | "Resumed";

const DEFAULT_BADGES: Record<BadgeName, string> = {
  Blind: "◌",
  "Read-only": "⊖",
  Resumed: "↻",
};

const DEFAULT_ICONS: Record<RoleName, string | undefined> = {
  subagent: undefined,
  scout: undefined,
  oracle: undefined,
};

let icons: Record<RoleName, string | undefined> = { ...DEFAULT_ICONS };
let badges: Record<BadgeName, string> = { ...DEFAULT_BADGES };

export function configureRoleIcons(pi: ExtensionAPI): void {
  const section = (pi.getSettings() as Record<string, unknown> | undefined)?.subagent;
  const value = section && typeof section === "object" && !Array.isArray(section)
    ? section as Record<string, unknown>
    : undefined;
  const next = { ...DEFAULT_ICONS };
  for (const role of ["subagent", "scout", "oracle"] as const) {
    const raw = role === "subagent"
      ? value?.icon
      : (value?.[role] as Record<string, unknown> | undefined)?.icon;
    if (typeof raw === "string" && raw.trim() && !/[\x00-\x1f\x7f-\x9f]/.test(raw)) next[role] = raw.trim();
  }
  icons = next;
  const configuredBadges = value?.badges;
  const nextBadges = { ...DEFAULT_BADGES };
  if (configuredBadges && typeof configuredBadges === "object" && !Array.isArray(configuredBadges)) {
    for (const badge of ["Blind", "Read-only", "Resumed"] as const) {
      const raw = (configuredBadges as Record<string, unknown>)[badge];
      if (typeof raw === "string" && raw.trim() && !/[\x00-\x1f\x7f-\x9f]/.test(raw)) nextBadges[badge] = raw.trim();
    }
  }
  badges = nextBadges;
}

export function resetRoleIcons(): void {
  icons = { ...DEFAULT_ICONS };
  badges = { ...DEFAULT_BADGES };
}

export function roleIcon(role: string): string | undefined {
  return role in icons ? icons[role as RoleName] : undefined;
}

export function badgeIcon(badge: string): string {
  return badge in badges ? badges[badge as BadgeName] : badge;
}

/** Use only the configured marker when present; otherwise preserve the role name. */
export function formatRoleName(role: string): string {
  const icon = roleIcon(role);
  return icon ? icon : role;
}
