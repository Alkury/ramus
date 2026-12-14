// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Strings for actions that the Swift port adds (Java offered them only
// through drag & drop or keyboard handling, so the .properties files have no titles). Keys are
// prefixed "Swift." so they never clash with Java keys.

import Foundation

extension QualifierStrings {
    static let additions: [QualifierLanguage: [String: String]] = [
        .english: [
            "Swift.Action.InsertElement": "Insert item",
            "Swift.Action.CopyElementsToQualifier": "Copy item(s) to other catalog",
            "Swift.Action.MoveUp": "Move up",
            "Swift.Action.MoveDown": "Move down",
            "Swift.Action.MoveLeft": "Move left (outdent)",
            "Swift.Action.MoveRight": "Move right (indent)",
            "Swift.Action.Cut": "Cut",
            "Swift.Action.Copy": "Copy",
            "Swift.Action.Paste": "Paste",
            "Swift.Action.Rename": "Rename",
            "Swift.Delete.HasChildren": "Items with child items can not be deleted.",
            "Swift.Delete.NotAllowed": "You are not allowed to delete the selected items.",
        ],
        .russian: [
            "Swift.Action.InsertElement": "Вставить элемент",
            "Swift.Action.CopyElementsToQualifier": "Копировать элемент(ы) в другой классификатор",
            "Swift.Action.MoveUp": "Переместить вверх",
            "Swift.Action.MoveDown": "Переместить вниз",
            "Swift.Action.MoveLeft": "Переместить влево (на уровень выше)",
            "Swift.Action.MoveRight": "Переместить вправо (на уровень ниже)",
            "Swift.Action.Cut": "Вырезать",
            "Swift.Action.Copy": "Копировать",
            "Swift.Action.Paste": "Вставить",
            "Swift.Action.Rename": "Переименовать",
            "Swift.Delete.HasChildren": "Элементы, имеющие дочерние элементы, удалить нельзя.",
            "Swift.Delete.NotAllowed": "У вас нет прав на удаление выбранных элементов.",
        ],
        .ukrainian: [
            "Swift.Action.InsertElement": "Вставити елемент",
            "Swift.Action.CopyElementsToQualifier": "Копіювати елемент(и) до іншого класифікатора",
            "Swift.Action.MoveUp": "Перемістити вгору",
            "Swift.Action.MoveDown": "Перемістити вниз",
            "Swift.Action.MoveLeft": "Перемістити ліворуч (на рівень вище)",
            "Swift.Action.MoveRight": "Перемістити праворуч (на рівень нижче)",
            "Swift.Action.Cut": "Вирізати",
            "Swift.Action.Copy": "Копіювати",
            "Swift.Action.Paste": "Вставити",
            "Swift.Action.Rename": "Перейменувати",
            "Swift.Delete.HasChildren": "Елементи, що мають дочірні елементи, видалити неможливо.",
            "Swift.Delete.NotAllowed": "Ви не маєте прав на видалення вибраних елементів.",
        ],
    ]
}
