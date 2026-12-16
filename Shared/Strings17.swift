import Foundation

/// Strings added in version 1.7 (cards and accounts, transfers, backups, trips, duplicates).
extension L10n {
    static let v17: [String: (String, String)] = [
        // cards and accounts
        "cards": ("بطاقاتك", "Your cards"), "cardsT": ("بطاقاتك وحساباتك", "Cards and accounts"),
        "cardN": ("بطاقة \u{2066}••{n}\u{2069}", "Card ••{n}"), "acctN": ("حساب \u{2066}••{n}\u{2069}", "Account ••{n}"),
        "creditCard": ("بطاقة ائتمان", "Credit card"), "debitCard": ("بطاقة خصم", "Debit card"), "acctKind": ("حساب بنكي", "Bank account"),
        "spentCycleS": ("صرف هالشهر", "Spent this month"), "lastCycleS": ("الشهر اللي فات", "Last month"),
        "inCycleS": ("دخل هالشهر", "In this month"), "txCountS": ("عمليات هالشهر", "This month"),
        "limitLeft": ("الحد المتاح", "Available limit"), "limitAt": ("حسب رسالة {d}", "From the message on {d}"),
        "limitTotal": ("الحد الكلي", "Total limit"), "limitUsed": ("مستخدم {u} من {t}", "{u} used of {t}"),
        "limitPh": ("مثلاً 10000", "e.g. 10000"), "limitHint": ("اكتب حد البطاقة الكلي عشان نحسب كم استخدمت منه.", "Enter the card’s total limit to see how much of it is used."),
        "cardName": ("الاسم", "Name"), "cardNamePh": ("مثلاً بطاقة السفر", "e.g. Travel card"),
        "isCredit": ("بطاقة ائتمان (كريدت)", "Credit card"),
        "acctBal": ("رصيد الحساب", "Account balance"), "balAt": ("آخر رسالة {d}", "Last message {d}"),
        "fromAcct": ("تسحب من حساب \u{2066}••{n}\u{2069}", "Draws from account ••{n}"),
        "cardCats": ("وين راحت هالشهر", "Where it went this month"), "cardTxs": ("العمليات", "Transactions"),
        "cardSettings": ("إعدادات البطاقة", "Card settings"),
        "noCardsT": ("ما فيه بطاقات للحين", "No cards yet"),
        "noCardsP": ("أول ما توصل رسالة بنك فيها رقم البطاقة أو الحساب، بتطلع هنا لحالها.", "As soon as a bank message with a card or account number arrives, it shows up here."),
        "cardsFoot": ("كل بطاقة مصروفها لحالها. التحويل بين بطاقاتك وحساباتك يطلع خصم من وحدة ودخل في الثانية، وما ينحسب صرف ولا دخل.",
                      "Each card’s spending is kept apart. Moving money between your own cards and accounts shows as out of one and into the other, and counts as neither spending nor income."),
        "transfersMonth": ("تحويلات بين حساباتك", "Transfers between your accounts"),
        "olderTx": ("وعمليات أقدم: {n}", "And {n} older"), "showAll": ("اعرض الكل", "Show all"),
        "nCardsMore": ("الكل", "All"),

        // transfers
        "trTo": ("تحويل إلى {c}", "Transfer to {c}"), "trFrom": ("تحويل من {c}", "Transfer from {c}"),
        "trOwn": ("تحويل بين حساباتك", "Between your accounts"), "trToggle": ("تحويل بين حساباتي", "Transfer between my accounts"),
        "trToggleP": ("ما ينحسب صرف ولا دخل", "Counted as neither spending nor income"),
        "trT": ("تحويل بين حساباتك", "Transfer between your accounts"),
        "trP": ("طلعت من {a} ودخلت {b}، فما تنحسب صرف ولا دخل.", "Left {a} and arrived in {b}, so it counts as neither spending nor income."),
        "trP1": ("علّمتها تحويل بين حساباتك، فما تنحسب صرف ولا دخل.", "Marked as a transfer between your accounts, so it counts as neither spending nor income."),
        "trOther": ("افتح الطرف الثاني", "Open the other side"), "trNot": ("مو تحويل", "Not a transfer"),
        "trOut": ("طالع", "Out"), "trIn": ("داخل", "In"),
        "nTransferT": ("⇄ تحويل بين حساباتك: {a} ر.ق", "⇄ Transfer between your accounts: QAR {a}"),
        "nTransferB": ("من {f} إلى {t} · ما ينحسب صرف ولا دخل", "From {f} to {t} · not counted as spending or income"),

        // backup
        "backup": ("النسخ الاحتياطي", "Backup"), "backupAuto": ("نسخة تلقائية كل يوم", "Automatic daily backup"),
        "backupNow": ("انسخ الحين", "Back up now"), "backupDone": ("انحفظت نسخة ✓", "Backup saved ✓"),
        "backupFail": ("ما قدرنا نحفظ النسخة", "Couldn’t save the backup"), "backupLast": ("آخر نسخة", "Last backup"),
        "backupNever": ("ولا نسخة للحين", "None yet"), "backupWhere": ("تنحفظ في", "Saved in"),
        "backupPhone": ("تطبيق الملفات", "The Files app"),
        "backupFolder": ("نسخة في مجلد ثاني", "Also copy to a folder"), "backupPick": ("اختر مجلد", "Choose"),
        "backupFolderOff": ("وقّف النسخ لهذا المجلد", "Stop copying to this folder"),
        "backupFolderOK": ("بننسخ كل نسخة لـ «{f}» بعد ✓", "Every backup is copied to “{f}” too ✓"),
        "backupFolderBad": ("ما قدرنا نوصل للمجلد، اختره مرة ثانية", "Couldn’t reach the folder; choose it again"),
        "backupFoot": ("تلقاها في تطبيق الملفات داخل مجلد Masroufi على الآيفون. اختر مجلد في iCloud Drive عشان تبقى النسخ حتى لو حذفت التطبيق أو غيّرت جوالك.",
                       "Find them in the Files app, in the Masroufi folder on your iPhone. Choose a folder in iCloud Drive so they stay even if you delete the app or change phones."),
        "backupList": ("النسخ المحفوظة", "Saved backups"), "backupTx": ("{n} عملية", "{n} transactions"),
        "backupBefore": ("قبل الاسترجاع", "Before restoring"), "backupBeforeWipe": ("قبل الحذف", "Before deleting"),
        "restoreQ": ("ترجع بياناتك لهذي النسخة؟", "Restore this backup?"),
        "restoreMsg": ("بياناتك الحالية تنحفظ نسخة قبل الاسترجاع، فتقدر ترجع لها.", "Your current data is backed up first, so you can go back to it."),
        "restore": ("استرجع", "Restore"), "restoreFile": ("استرجاع من ملف", "Restore from a file"),
        "restored": ("رجعت بياناتك ✓ ({n} عملية)", "Restored ✓ ({n} transactions)"),
        "restoreBad": ("هذا الملف مو نسخة من مصروفي", "This file isn’t a Masroufi backup"),
        "backupDelete": ("احذف النسخة", "Delete backup"), "backupShare": ("شارك النسخة", "Share backup"),
        "backupSub": ("كل يوم · آخر نسخة {d}", "Daily · last {d}"),

        // trips
        "trips": ("رحلاتك", "Your trips"), "tripsSub": ("صرفك برا قطر، مجموع لكل رحلة", "Spending abroad, grouped by trip"),
        "noTripsT": ("ما فيه رحلات للحين", "No trips yet"),
        "noTripsP": ("أي صرف بعملة ثانية أو في مدينة برا قطر ينجمع هنا كرحلة لحاله.", "Spending in another currency or in a city abroad is grouped here into trips by itself."),
        "perDayS": ("باليوم", "per day"), "tripTop": ("أكثر الأماكن", "Top places"), "tripCats": ("على إيش راحت", "What it went on"),
        "tripAbroad": ("رحلة برا", "Trip abroad"), "tripsN": ("{n} رحلات", "{n} trips"), "tripTx": ("{n} عملية", "{n} purchases"),

        // duplicates
        "dupes": ("تنظيف المكرر", "Clean up duplicates"), "dupesNone": ("ما فيه مكرر 👌", "No duplicates 👌"),
        "dupesNoneP": ("كل عملية مسجلة مرة وحدة.", "Every transaction is recorded once."),
        "dupesP": ("نفس المبلغ ونفس المكان ونفس الوقت تقريباً. احذف النسخة الزايدة، أو قل إنها مو مكررة إذا دفعت مرتين فعلاً.",
                   "Same amount, same place, about the same time. Delete the extra copy, or say it isn’t one if you really paid twice."),
        "dupeDel": ("احذف المكرر", "Delete the copy"), "dupeKeep": ("مو مكرر", "Not a duplicate"),
        "dupeAll": ("احذف كل المكرر ({n})", "Delete all copies ({n})"), "dupeAllQ": ("تحذف {n} عمليات مكررة؟", "Delete {n} duplicate transactions?"),
        "dupesDone": ("انحذف {n} ✓", "Deleted {n} ✓"), "dupeFirst": ("الأولى", "First"), "dupeSecond": ("الثانية (بتنحذف)", "Second (will be deleted)"),
    ]
}
