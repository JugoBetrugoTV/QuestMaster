--[[
    QuestMaster Database Flavor Marker
    ----------------------------------
    Identifies which of the four bundled databases the client actually loaded.
    Each flavor's TOC pulls in its own folder, so this is the only reliable way
    to tell them apart at runtime - and the only way to notice that a client
    picked an unexpected manifest (see DB:HasFlavorMismatch).

    This folder holds the Outland data and is loaded by: TBC Anniversary.
]]

QMData = QMData or {}
QMData.dataFlavor = "TBC"
