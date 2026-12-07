alter table public.profile_customizations
  drop constraint profile_customizations_background_color_check,
  drop constraint profile_customizations_accent_color_check,
  drop constraint profile_customizations_gradient_color_check,
  add constraint profile_customizations_background_color_check
    check (background_color ~ '^#[0-9A-Fa-f]{6}$'),
  add constraint profile_customizations_accent_color_check
    check (accent_color ~ '^#[0-9A-Fa-f]{6}$'),
  add constraint profile_customizations_gradient_color_check
    check (gradient_color = '' or gradient_color ~ '^#[0-9A-Fa-f]{6}$'),
  add column badge_color text not null default ''
    check (badge_color = '' or badge_color ~ '^#[0-9A-Fa-f]{6}$'),
  add column badge_animation text not null default ''
    check (badge_animation in (
      '', 'none', 'pulse', 'fade', 'pop', 'float', 'sway',
      'glow', 'shine', 'sparkle', 'slide', 'reveal'
    ));
