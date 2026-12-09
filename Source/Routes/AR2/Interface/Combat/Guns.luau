local Base = require("@routes/Base")

return function(self)
    local Tab = Base.Window:Tab({
        Name = "Guns",
        Icon = "bullet",
    })

    local Section = Tab:Section({ Name = "Gun Modifications", Side = 1 })
    Section:Toggle({
        Name = "No Recoil",
        Default = false,
        Flag = "Guns/NoRecoil"
    })

    Section:Toggle({
        Name = "No Spread",
        Default = false,
        Flag = "Guns/NoSpread"
    })
end
