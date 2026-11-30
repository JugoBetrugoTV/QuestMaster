--[[
    QuestMaster Database Flavor Marker
    ----------------------------------
    Identifies which of the four bundled databases the client actually loaded.
    Each flavor's TOC pulls in its own folder, so this is the only reliable way
    to tell them apart at runtime - and the only way to notice that a client
    picked an unexpected manifest (see DB:HasFlavorMismatch).

    This folder holds the Vanilla data and is loaded by: Classic Era / SoD / Hardcore / WoW Forever.
]]

QMData = QMData or {}
QMData.dataFlavor = "Classic"
