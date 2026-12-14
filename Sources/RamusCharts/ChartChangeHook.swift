// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.gui.{ChartChangeHook,AbstractChartChangeHook,
// DefaultChartChangeHook}, com.ramussoft.chart.gui.event.{ChartSourceListener,ChartSourceAdapter,
// ChartSourceEvent}, and the engine-listener logic of ChartView / ChartSetView (which views
// to refresh when the model changes).

import Foundation
import RamusCore

/// Java gui `ChartSourceListener` (renamed: chart-common already has a `ChartSourceListener`).
public protocol ChartChangeListener: AnyObject {
    /// A value of one of the chart's data elements changed: recompute.
    func sourceChanged()
    /// The chart element was deleted: close the view.
    func chartRemoved()
}

/// Java `ChartChangeHook`.
public protocol ChartChangeHook: AnyObject {
    func addChartChangeListener(_ listener: ChartChangeListener)
    func removeChartChangeListener(_ listener: ChartChangeListener)
    func chartChangeListeners() -> [ChartChangeListener]
    func close()
    /// Java `reinit(ChartSource)`: the definition changed, re-read its element list.
    func reinit(_ chartSource: ChartSource)
}

/// Java `AbstractChartChangeHook` / `DefaultChartChangeHook`: watches the attribute values of
/// the chart's elements (all qualifiers) and the deletion of the chart element.
open class DefaultChartChangeHook: ChartChangeHook {
    public let engine: Engine
    public let element: Element
    public private(set) var elements: [Element]
    private var listeners: [ChartChangeListener] = []
    private var attributeListener: ElementAttributeAdapter!
    private var elementListener: ElementAdapter!
    private let chartsQualifier: Qualifier

    public init(engine: Engine, element: Element, chartSource: ChartSource) {
        self.engine = engine
        self.element = element
        self.elements = chartSource.elements()
        self.chartsQualifier = ChartPlugin.chartsQualifier(engine: engine)
        attributeListener = ElementAttributeAdapter { [weak self] e in
            guard let self = self, let el = e.element, self.elements.contains(el) else { return }
            for l in self.listeners { l.sourceChanged() }
        }
        elementListener = ElementAdapter(elementDeleted: { [weak self] e in
            guard let self = self, let old = e.oldElement, old == self.element else { return }
            for l in self.listeners { l.chartRemoved() }
        })
        engine.addElementAttributeListener(attributeListener, qualifier: nil)
        engine.addElementListener(elementListener, qualifier: chartsQualifier)
    }

    public func addChartChangeListener(_ listener: ChartChangeListener) { listeners.append(listener) }
    public func removeChartChangeListener(_ listener: ChartChangeListener) { listeners.removeAll { $0 === listener } }
    public func chartChangeListeners() -> [ChartChangeListener] { listeners }

    open func close() {
        engine.removeElementAttributeListener(attributeListener, qualifier: nil)
        engine.removeElementListener(elementListener, qualifier: chartsQualifier)
    }

    open func reinit(_ chartSource: ChartSource) { elements = chartSource.elements() }
}

/// What an open chart view must do (Java `ChartView` reactions).
public enum ChartViewEvent: Equatable {
    /// Data or definition changed: call `ChartOperations.chartResult` again.
    case reload
    /// The chart was renamed (tab / internal-frame title); a reload follows.
    case titleChanged(String)
    /// The chart was deleted: close the view.
    case removed
}

/// The model side of Java `ChartView`: combines the change hook with the stream listener
/// (definition rewritten by the preferences dialog) and the name listener. Call `close()`
/// when the view goes away.
public final class ChartViewObserver {
    public let engine: Engine
    public private(set) var chart: Element
    private let path: String?
    private var hook: ChartChangeHook?
    private var streamListener: StreamAdapter!
    private var nameListener: ElementAttributeAdapter!
    private var hookListener: HookListener!
    private let onEvent: (ChartViewEvent) -> Void

    private final class HookListener: ChartChangeListener {
        weak var owner: ChartViewObserver?
        func sourceChanged() { owner?.onEvent(.reload) }
        func chartRemoved() { owner?.onEvent(.removed) }
    }

    public init(engine: Engine, chart: Element, onEvent: @escaping (ChartViewEvent) -> Void) {
        self.engine = engine
        self.chart = chart
        self.onEvent = onEvent
        self.path = ChartSource.preferencesPath(engine: engine, chart: chart)
        let source = ChartSource(engine: engine)
        source.load(chart: chart)
        hook = ChartTypeRegistry.shared.chartType(source.chartType)?
            .createChartChangeHook(engine: engine, element: chart, chartSource: source)
            ?? DefaultChartChangeHook(engine: engine, element: chart, chartSource: source)
        hookListener = HookListener()
        hookListener.owner = self
        hook?.addChartChangeListener(hookListener)

        streamListener = StreamAdapter(streamUpdated: { [weak self] e in
            guard let self = self, e.path == self.path else { return }
            let s = ChartSource(engine: self.engine)
            s.load(chart: self.chart)
            self.hook?.reinit(s)
            self.onEvent(.reload)
        })
        engine.addStreamListener(streamListener)

        let nameAttribute = ChartStandardAttributesRegistry.current.nameAttribute(engine: engine)
        nameListener = ElementAttributeAdapter { [weak self] e in
            guard let self = self, let el = e.element, el == self.chart, let a = e.attribute, a == nameAttribute else { return }
            self.chart = el
            let title = e.newValue as? String ?? ""
            self.onEvent(.titleChanged(title))
            self.onEvent(.reload)
        }
        engine.addElementAttributeListener(nameListener, qualifier: ChartPlugin.chartsQualifier(engine: engine))
    }

    public func close() {
        engine.removeStreamListener(streamListener)
        engine.removeElementAttributeListener(nameListener, qualifier: ChartPlugin.chartsQualifier(engine: engine))
        hook?.close()
        hook = nil
    }
}

/// What an open chart-set view must do (Java `ChartSetView` reactions).
public enum ChartSetViewEvent: Equatable {
    /// A complete new link for this set appeared (drop, undo of a delete, ...): add a window.
    case chartAdded(ChartBounds)
    /// A link's x/y/width/height changed (undo/redo, other client): move/resize its window.
    case boundsChanged(ChartBounds)
    /// A link was deleted: close its window (`linkId`).
    case chartRemoved(linkId: Int)
    /// The set was renamed.
    case titleChanged(String)
    /// The set was deleted: close the view.
    case chartSetRemoved
}

/// The model side of Java `ChartSetView`'s listeners. Charts inside the set are observed
/// separately with one `ChartViewObserver` each (Java nested a `ChartView` per frame).
public final class ChartSetViewObserver {
    public let engine: Engine
    public private(set) var chartSet: Element
    private var known: [Int: ChartBounds] = [:]
    private var listeners: [AnyObject] = []
    private let onEvent: (ChartSetViewEvent) -> Void

    public init(engine: Engine, chartSet: Element, onEvent: @escaping (ChartSetViewEvent) -> Void) {
        self.engine = engine
        self.chartSet = chartSet
        self.onEvent = onEvent
        for b in ChartPlugin.chartBounds(engine: engine, chartSet: chartSet) { known[b.link.id] = b }

        let sets = ChartPlugin.chartSetsQualifier(engine: engine)
        let links = ChartPlugin.chartLinksQualifier(engine: engine)
        let nameAttribute = ChartStandardAttributesRegistry.current.nameAttribute(engine: engine)

        let setName = ElementAttributeAdapter { [weak self] e in
            guard let self = self, let el = e.element, el == self.chartSet else { return }
            self.chartSet = el
            if let a = e.attribute, a == nameAttribute { self.onEvent(.titleChanged(e.newValue as? String ?? "")) }
        }
        engine.addElementAttributeListener(setName, qualifier: sets)

        let bounds = ElementAttributeAdapter { [weak self] e in self?.boundsChanged(e) }
        engine.addElementAttributeListener(bounds, qualifier: links)

        let linkDeleted = ElementAdapter(elementDeleted: { [weak self] e in
            guard let self = self, let old = e.oldElement, self.known.removeValue(forKey: old.id) != nil else { return }
            self.onEvent(.chartRemoved(linkId: old.id))
        })
        engine.addElementListener(linkDeleted, qualifier: links)

        let setDeleted = ElementAdapter(elementDeleted: { [weak self] e in
            guard let self = self, let old = e.oldElement, old == self.chartSet else { return }
            self.onEvent(.chartSetRemoved)
        })
        engine.addElementListener(setDeleted, qualifier: sets)
        listeners = [setName, bounds, linkDeleted, setDeleted]
    }

    /// Current layout as last reported.
    public var layout: ChartSetLayout {
        ChartSetLayout(chartSet: chartSet, items: known.values.sorted { $0.link.id < $1.link.id })
    }

    private func boundsChanged(_ e: AttributeEvent) {
        guard e.newValue != nil, let link = e.element, let attribute = e.attribute else { return }
        if var b = known[link.id] {
            let v = chartValueAsDouble(e.newValue) ?? 0
            if attribute == ChartPlugin.chartInSetX(engine: engine) { b.x = v }
            else if attribute == ChartPlugin.chartInSetY(engine: engine) { b.y = v }
            else if attribute == ChartPlugin.chartInSetWidth(engine: engine) { b.width = v }
            else if attribute == ChartPlugin.chartInSetHeight(engine: engine) { b.height = v }
            else { return }
            known[link.id] = b
            onEvent(.boundsChanged(b))
            return
        }
        // Java: a link is shown once all six attributes are present and it belongs to this set.
        guard chartValueAsInt(engine.attributeValue(element: link, attribute: ChartPlugin.chartSetAttribute(engine: engine))) == chartSet.id,
              let chartId = chartValueAsInt(engine.attributeValue(element: link, attribute: ChartPlugin.chartAttribute(engine: engine))),
              let chart = engine.element(withId: chartId),
              let x = chartValueAsDouble(engine.attributeValue(element: link, attribute: ChartPlugin.chartInSetX(engine: engine))),
              let y = chartValueAsDouble(engine.attributeValue(element: link, attribute: ChartPlugin.chartInSetY(engine: engine))),
              let w = chartValueAsDouble(engine.attributeValue(element: link, attribute: ChartPlugin.chartInSetWidth(engine: engine))),
              let h = chartValueAsDouble(engine.attributeValue(element: link, attribute: ChartPlugin.chartInSetHeight(engine: engine)))
        else { return }
        let b = ChartBounds(x: x, y: y, width: w, height: h, chart: chart, link: link)
        known[link.id] = b
        onEvent(.chartAdded(b))
    }

    public func close() {
        guard listeners.count == 4 else { return }
        let sets = ChartPlugin.chartSetsQualifier(engine: engine)
        let links = ChartPlugin.chartLinksQualifier(engine: engine)
        if let l = listeners[0] as? ElementAttributeListener { engine.removeElementAttributeListener(l, qualifier: sets) }
        if let l = listeners[1] as? ElementAttributeListener { engine.removeElementAttributeListener(l, qualifier: links) }
        if let l = listeners[2] as? ElementListener { engine.removeElementListener(l, qualifier: links) }
        if let l = listeners[3] as? ElementListener { engine.removeElementListener(l, qualifier: sets) }
        listeners = []
    }
}
