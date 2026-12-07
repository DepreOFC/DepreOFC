local M1Config = {
  Damage = 5,
  CriticalChance = 0.10,
  CriticalDamage = 10,
  StunDuration = 1.0,

  AttackWalkSpeed = 5,
  DefaultWalkSpeed = 16,

  DashDistance = 4,
  ComboWindow = 0.6, -- tempo máximo entre cliques para manter o combo
  CooldownAfterFullCombo = 1.0,

  Hitbox = {
    Size = Vector3.new(5, 5, 6),
    ForwardOffset = 4,
    Lifetime = 0.15,
    Transparency = 0.7,
    Color = Color3.fromRGB(255, 80, 80),
  },

  Animations = {
    Right = nil, -- ex: "rbxassetid://1234567890"
    Left = nil,  -- ex: "rbxassetid://0987654321"
  },

  EffectsPath = { "Effects", "Zenitsu" },
  Effects = {
    Right = "CorteM1Right",
    Left = "CorteM1Left",
    Lifetime = 2.0,
  },
}

return M1Config
