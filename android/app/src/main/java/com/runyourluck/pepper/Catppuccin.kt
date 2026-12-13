package com.runyourluck.pepper

enum class Flavor(val id: String, val label: String) {
    MOCHA("mocha", "Mocha"),
    MACCHIATO("macchiato", "Macchiato"),
    FRAPPE("frappe", "Frappé"),
    LATTE("latte", "Latte");

    companion object {
        fun fromId(id: String?): Flavor = entries.firstOrNull { it.id == id } ?: MOCHA
    }
}

data class Palette(
    val crust: Int,
    val mantle: Int,
    val base: Int,
    val surface0: Int,
    val surface1: Int,
    val surface2: Int,
    val overlay0: Int,
    val text: Int,
    val subtext: Int,
    val mauve: Int,
    val red: Int,
    val pink: Int,
    val peach: Int,
    val green: Int,
    val sapphire: Int,
    val blue: Int,
    val lavender: Int,
    val dark: Boolean,
)

object Catppuccin {
    fun palette(flavor: Flavor): Palette = when (flavor) {
        Flavor.MOCHA -> Palette(
            crust = 0xFF11111B.toInt(), mantle = 0xFF181825.toInt(), base = 0xFF1E1E2E.toInt(),
            surface0 = 0xFF313244.toInt(), surface1 = 0xFF45475A.toInt(), surface2 = 0xFF585B70.toInt(),
            overlay0 = 0xFF6C7086.toInt(), text = 0xFFCDD6F4.toInt(), subtext = 0xFFA6ADC8.toInt(),
            mauve = 0xFFCBA6F7.toInt(), red = 0xFFF38BA8.toInt(), pink = 0xFFF5C2E7.toInt(),
            peach = 0xFFFAB387.toInt(), green = 0xFFA6E3A1.toInt(), sapphire = 0xFF74C7EC.toInt(),
            blue = 0xFF89B4FA.toInt(), lavender = 0xFFB4BEFE.toInt(), dark = true,
        )
        Flavor.MACCHIATO -> Palette(
            crust = 0xFF181926.toInt(), mantle = 0xFF1E2030.toInt(), base = 0xFF24273A.toInt(),
            surface0 = 0xFF363A4F.toInt(), surface1 = 0xFF494D64.toInt(), surface2 = 0xFF5B6078.toInt(),
            overlay0 = 0xFF6E738D.toInt(), text = 0xFFCAD3F5.toInt(), subtext = 0xFFA5ADCB.toInt(),
            mauve = 0xFFC6A0F6.toInt(), red = 0xFFED8796.toInt(), pink = 0xFFF5BDE6.toInt(),
            peach = 0xFFF5A97F.toInt(), green = 0xFFA6DA95.toInt(), sapphire = 0xFF7DC4E4.toInt(),
            blue = 0xFF8AADF4.toInt(), lavender = 0xFFB7BDF8.toInt(), dark = true,
        )
        Flavor.FRAPPE -> Palette(
            crust = 0xFF232634.toInt(), mantle = 0xFF292C3C.toInt(), base = 0xFF303446.toInt(),
            surface0 = 0xFF414559.toInt(), surface1 = 0xFF51576D.toInt(), surface2 = 0xFF626880.toInt(),
            overlay0 = 0xFF737994.toInt(), text = 0xFFC6D0F5.toInt(), subtext = 0xFFA5ADCE.toInt(),
            mauve = 0xFFCA9EE6.toInt(), red = 0xFFE78284.toInt(), pink = 0xFFF4B8E4.toInt(),
            peach = 0xFFEF9F76.toInt(), green = 0xFFA6D189.toInt(), sapphire = 0xFF85C1DC.toInt(),
            blue = 0xFF8CAAEE.toInt(), lavender = 0xFFBABBF1.toInt(), dark = true,
        )
        Flavor.LATTE -> Palette(
            crust = 0xFFDCE0E8.toInt(), mantle = 0xFFE6E9EF.toInt(), base = 0xFFEFF1F5.toInt(),
            surface0 = 0xFFCCD0DA.toInt(), surface1 = 0xFFBCC0CC.toInt(), surface2 = 0xFFACB0BE.toInt(),
            overlay0 = 0xFF9CA0B0.toInt(), text = 0xFF4C4F69.toInt(), subtext = 0xFF6C6F85.toInt(),
            mauve = 0xFF8839EF.toInt(), red = 0xFFD20F39.toInt(), pink = 0xFFEA76CB.toInt(),
            peach = 0xFFFE640B.toInt(), green = 0xFF40A02B.toInt(), sapphire = 0xFF209FB5.toInt(),
            blue = 0xFF1E66F5.toInt(), lavender = 0xFF7287FD.toInt(), dark = false,
        )
    }
}
