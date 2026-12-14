// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.core.{ChartLinkPersistent,
// TableChartPersistent}.

import Foundation
import RamusCore

/// Java `ChartLinkPersistent` — value of a `Chart.Link` attribute: the linked chart element.
///
/// `@Table(name = "chart_links")` (ONE_TO_ONE), inherits `attributeId`/`elementId` from
/// `AbstractPersistent`; `@Long(id = 2) otherElementId`. The core `.rsf` codec treats
/// `otherElementId` as an element reference (Java `PersistentCodec.REFERENCE_EXCEPTIONS`).
public final class ChartLinkPersistent: AbstractPersistent {
    public var otherElementId: Int = 0

    public override class var schema: PersistentSchema {
        .define(ChartLinkPersistent.self,
                javaClass: "com.ramussoft.chart.core.ChartLinkPersistent",
                table: "chart_links", fields: [
                    .long("otherElementId", id: 2, \.otherElementId),
                ])
    }
}

/// Java `TableChartPersistent` — *attribute property* of a `Chart.TableChart` attribute: the
/// chart element whose definition is applied to every element's table rows.
///
/// `@Table(name = "table_charts")` (ONE_TO_ONE), extends `Persistent` directly:
/// `@Attribute(id = 0, autoset = true, primary = true) attributeId`, `@Long(id = 1) otherElementId`.
public final class TableChartPersistent: Persistent {
    public var attributeId: Int = 0
    public var otherElementId: Int = 0

    public override class var schema: PersistentSchema {
        .define(TableChartPersistent.self,
                javaClass: "com.ramussoft.chart.core.TableChartPersistent",
                table: "table_charts", fields: [
                    .attribute("attributeId", id: 0, \.attributeId, autoset: true, primary: true),
                    .long("otherElementId", id: 1, \.otherElementId),
                ])
    }
}
