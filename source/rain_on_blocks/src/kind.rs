//! Which sound a drop makes on a block, by the block's id.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind { Metal, Glass, Fabric, Foliage, Water, Hot, Crystal, Music, Bell }

impl Kind {
    pub const ALL: [Kind; 9] = [Kind::Metal, Kind::Glass, Kind::Fabric, Kind::Foliage, Kind::Water,
        Kind::Hot, Kind::Crystal, Kind::Music, Kind::Bell];

    pub fn key(self) -> &'static str {
        match self {
            Kind::Metal => "metal", Kind::Glass => "glass", Kind::Fabric => "fabric",
            Kind::Foliage => "foliage", Kind::Water => "water", Kind::Hot => "hot",
            Kind::Crystal => "crystal", Kind::Music => "music", Kind::Bell => "bell",
        }
    }

    /// Ticks before another of the same kind is heard: ringing sounds pile up quickly.
    pub fn rest(self) -> u8 {
        match self {
            Kind::Crystal | Kind::Music => 12,
            Kind::Bell => 25,
            Kind::Hot => 5,
            _ => 1,
        }
    }

    /// Sound event, volume, lowest and highest pitch, chance that a drop is heard.
    pub fn sound(self) -> (&'static str, f32, f32, f32, f32) {
        match self {
            Kind::Metal => ("minecraft:block.metal.hit", 0.22, 1.5, 2.0, 0.8),
            Kind::Glass => ("minecraft:block.glass.hit", 0.16, 1.6, 2.0, 0.8),
            Kind::Fabric => ("minecraft:block.wool.hit", 0.30, 0.6, 0.9, 0.8),
            Kind::Foliage => ("minecraft:block.azalea_leaves.hit", 0.16, 1.2, 1.7, 0.4),
            Kind::Water => ("minecraft:block.pointed_dripstone.drip_water", 0.35, 0.9, 1.5, 0.35),
            Kind::Hot => ("minecraft:block.fire.extinguish", 0.06, 1.7, 2.0, 0.3),
            Kind::Crystal => ("minecraft:block.amethyst_block.chime", 0.35, 0.8, 1.6, 0.5),
            Kind::Music => ("minecraft:block.note_block.harp", 0.12, 0.5, 2.0, 0.25),
            Kind::Bell => ("minecraft:block.note_block.bell", 0.10, 0.5, 0.8, 0.25),
        }
    }

    pub fn of(id: &str) -> Option<Kind> {
        let id = id.strip_prefix("minecraft:").unwrap_or(id);
        let has = |words: &[&str]| words.iter().any(|w| id.contains(w));
        let ends = |words: &[&str]| words.iter().any(|w| id.ends_with(w));
        if id == "bell" { return Some(Kind::Bell); }
        if id == "note_block" || id == "jukebox" { return Some(Kind::Music); }
        if has(&["ore"]) && ends(&["_ore"]) || id.starts_with("raw_") { return None; }
        if id == "water" || id == "bubble_column" || id == "water_cauldron" { return Some(Kind::Water); }
        if id == "lava" || id == "magma_block" || id == "fire" || id == "soul_fire" || id == "lava_cauldron"
            || ends(&["campfire"]) { return Some(Kind::Hot); }
        if has(&["amethyst"]) { return Some(Kind::Crystal); }
        if has(&["glass"]) || id == "ice" || ends(&["_ice"]) { return Some(Kind::Glass); }
        if id == "moss_carpet" || id == "pale_moss_carpet" { return Some(Kind::Foliage); }
        if ends(&["_wool", "_carpet", "_bed", "_banner"]) { return Some(Kind::Fabric); }
        if has(&["copper", "lantern", "chain", "anvil", "rail"]) || ends(&["cauldron", "hopper"])
            || ["iron_block", "gold_block", "netherite_block", "diamond_block", "emerald_block", "lapis_block",
                "iron_bars", "iron_door", "iron_trapdoor", "heavy_core", "lightning_rod",
                "heavy_weighted_pressure_plate", "light_weighted_pressure_plate"].contains(&id)
        {
            // sea lantern and jack o'lantern are not metal, nor is a guard rail's namesake
            return (id != "sea_lantern" && id != "jack_o_lantern").then_some(Kind::Metal);
        }
        if ends(&["leaves", "_fern", "_bush", "_sapling", "_crop"]) || has(&["azalea", "vine", "dripleaf"])
            || ["short_grass", "tall_grass", "fern", "bush", "lily_pad", "sugar_cane", "wheat", "potatoes",
                "carrots", "beetroots", "moss_block", "moss_carpet", "leaf_litter"].contains(&id)
        { return Some(Kind::Foliage); }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::Kind::{self, *};
    #[test]
    fn kinds() {
        for (id, kind) in [("iron_block", Some(Metal)), ("waxed_cut_copper_stairs", Some(Metal)), ("copper_ore", None),
            ("raw_copper_block", None), ("lantern", Some(Metal)), ("sea_lantern", None), ("jack_o_lantern", None),
            ("red_stained_glass_pane", Some(Glass)), ("packed_ice", Some(Glass)), ("white_bed", Some(Fabric)),
            ("moss_carpet", Some(Foliage)), ("white_carpet", Some(Fabric)), ("oak_leaves", Some(Foliage)),
            ("water", Some(Water)), ("magma_block", Some(Hot)), ("soul_campfire", Some(Hot)),
            ("budding_amethyst", Some(Crystal)), ("note_block", Some(Music)), ("bell", Some(Bell)),
            ("stone", None), ("grass_block", None), ("bluebell", None), ("bedrock", None)] {
            assert_eq!(Kind::of(&format!("minecraft:{id}")), kind, "{id}");
        }
    }
}
