/* 辰光 Agent · Dependency-free SVG charts */
(function () {
  "use strict";

  const NS = "http://www.w3.org/2000/svg";
  const PALETTE = ["#2f6fe4", "#5e98ef", "#94c2f7", "#c9e2fb", "#1f57c3"];

  function fmt(value, format) {
    if (format === "millions") return Number(value).toFixed(2) + "M";
    if (format === "currency") return "¥" + Number(value).toLocaleString("zh-CN", { maximumFractionDigits: 0 });
    if (format === "seconds") return Number(value).toFixed(1) + "s";
    if (format === "score") return Number(value).toFixed(1);
    if (format === "percent") return Number(value).toFixed(1) + "%";
    return Number(value).toLocaleString("zh-CN");
  }

  function esc(str) {
    return String(str).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  }

  function linePath(points) {
    return points.map(function (p, i) { return (i === 0 ? "M" : "L") + p.x.toFixed(1) + " " + p.y.toFixed(1); }).join(" ");
  }

  function renderLine(container, cfg, width, height) {
    const labels = cfg.labels || [];
    const series = (cfg.series || []).map(function (s) { return { name: s.name, values: s.values || [], color: s.color || PALETTE[0], area: !!s.area }; });
    const allValues = series.flatMap(function (s) { return s.values; });
    if (!labels.length || !allValues.length) { container.innerHTML = ""; return; }
    const yMax = cfg.yMax != null ? cfg.yMax : Math.max.apply(null, allValues) * 1.15;
    const yMin = cfg.yMin != null ? cfg.yMin : 0;
    const ticks = cfg.yTicks || 4;
    const m = { top: 12, right: 12, bottom: 26, left: 42 };
    const w = width;
    const h = height;
    const plotW = w - m.left - m.right;
    const plotH = h - m.top - m.bottom;
    const stepX = labels.length > 1 ? plotW / (labels.length - 1) : 0;

    function xAt(i) { return m.left + stepX * i; }
    function yAt(v) { return m.top + plotH - ((v - yMin) / (yMax - yMin || 1)) * plotH; }

    let svg = '<svg viewBox="0 0 ' + w + " " + h + '" role="img" aria-label="' + esc(cfg.ariaLabel || "趋势图") + '" xmlns="' + NS + '">';
    for (let i = 0; i <= ticks; i++) {
      const value = yMin + ((yMax - yMin) / ticks) * i;
      const y = yAt(value);
      svg += '<line class="grid-line" x1="' + m.left + '" y1="' + y.toFixed(1) + '" x2="' + (w - m.right) + '" y2="' + y.toFixed(1) + '"/>';
      svg += '<text class="axis-text" x="' + (m.left - 7) + '" y="' + (y + 3.5).toFixed(1) + '" text-anchor="end">' + esc(fmt(value, cfg.yFormat)) + "</text>";
    }
    labels.forEach(function (label, i) {
      const show = labels.length <= 8 || i === 0 || i === labels.length - 1 || i % 2 === 0;
      if (!show) return;
      svg += '<text class="axis-text" x="' + xAt(i).toFixed(1) + '" y="' + (h - 8) + '" text-anchor="middle">' + esc(label) + "</text>";
    });
    series.forEach(function (s) {
      const pts = s.values.map(function (v, i) { return { x: xAt(i), y: yAt(v), v: v, label: labels[i] }; });
      if (s.area && pts.length) {
        const area = "M" + pts[0].x.toFixed(1) + " " + (m.top + plotH) + " " + pts.map(function (p) { return "L" + p.x.toFixed(1) + " " + p.y.toFixed(1); }).join(" ") + " L" + pts[pts.length - 1].x.toFixed(1) + " " + (m.top + plotH) + " Z";
        svg += '<path d="' + area + '" fill="' + s.color + '" opacity="0.1"/>';
      }
      svg += '<path class="series-line" d="' + linePath(pts) + '" stroke="' + s.color + '"/>';
      pts.forEach(function (p) {
        svg += '<circle class="series-dot" cx="' + p.x.toFixed(1) + '" cy="' + p.y.toFixed(1) + '" r="' + (pts.length > 9 ? 2.4 : 3.2) + '" fill="' + s.color + '"><title>' + esc(s.name + " · " + p.label + "：" + fmt(p.v, cfg.yFormat)) + "</title></circle>";
      });
    });
    svg += "</svg>";
    container.innerHTML = svg;
  }

  function renderSpark(container, cfg, width, height) {
    const s = cfg.series && cfg.series[0];
    const values = (s && s.values) || [];
    if (!s || !values.length) { container.innerHTML = ""; return; }
    const min = Math.min.apply(null, values);
    const max = Math.max.apply(null, values);
    const w = width;
    const h = height;
    const pad = 4;
    const stepX = values.length > 1 ? (w - pad * 2) / (values.length - 1) : 0;
    const pts = values.map(function (v, i) {
      return { x: pad + stepX * i, y: h - pad - ((v - min) / (max - min || 1)) * (h - pad * 2), v: v };
    });
    let svg = '<svg viewBox="0 0 ' + w + " " + h + '" aria-hidden="true" xmlns="' + NS + '">';
    const area = "M" + pts[0].x.toFixed(1) + " " + h + " " + pts.map(function (p) { return "L" + p.x.toFixed(1) + " " + p.y.toFixed(1); }).join(" ") + " L" + pts[pts.length - 1].x.toFixed(1) + " " + h + " Z";
    svg += '<path d="' + area + '" fill="' + s.color + '" opacity="0.12"/>';
    svg += '<path d="' + linePath(pts) + '" fill="none" stroke="' + s.color + '" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>';
    pts.forEach(function (p, i) {
      if (i === pts.length - 1 || i === 0) {
        svg += '<circle cx="' + p.x.toFixed(1) + '" cy="' + p.y.toFixed(1) + '" r="2.8" fill="#fff" stroke="' + s.color + '" stroke-width="1.8"/>';
      }
    });
    svg += "</svg>";
    container.innerHTML = svg;
  }

  function renderBar(container, cfg, width, height) {
    const labels = cfg.labels || [];
    const values = (cfg.series[0] && cfg.series[0].values) || [];
    if (!labels.length || !values.length) { container.innerHTML = ""; return; }
    const color = (cfg.series[0] && cfg.series[0].color) || PALETTE[0];
    const yMax = cfg.yMax != null ? cfg.yMax : Math.max.apply(null, values) * 1.2;
    const ticks = cfg.yTicks || 4;
    const m = { top: 12, right: 10, bottom: 26, left: 44 };
    const plotW = width - m.left - m.right;
    const plotH = height - m.top - m.bottom;
    const slot = plotW / Math.max(labels.length, 1);
    const barW = Math.min(34, slot * 0.52);

    let svg = '<svg viewBox="0 0 ' + width + " " + height + '" role="img" aria-label="' + esc(cfg.ariaLabel || "柱状图") + '" xmlns="' + NS + '">';
    for (let i = 0; i <= ticks; i++) {
      const value = (yMax / ticks) * i;
      const y = m.top + plotH - (value / (yMax || 1)) * plotH;
      svg += '<line class="grid-line" x1="' + m.left + '" y1="' + y.toFixed(1) + '" x2="' + (width - m.right) + '" y2="' + y.toFixed(1) + '"/>';
      svg += '<text class="axis-text" x="' + (m.left - 7) + '" y="' + (y + 3.5).toFixed(1) + '" text-anchor="end">' + esc(fmt(value, cfg.yFormat)) + "</text>";
    }
    values.forEach(function (v, i) {
      const barH = Math.max(2, (v / (yMax || 1)) * plotH);
      const x = m.left + slot * i + (slot - barW) / 2;
      const y = m.top + plotH - barH;
      svg += '<rect class="bar" x="' + x.toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + barW.toFixed(1) + '" height="' + barH.toFixed(1) + '" fill="' + color + '" opacity="' + (i === values.length - 1 ? "1" : "0.82") + '"><title>' + esc(labels[i] + "：" + fmt(v, cfg.yFormat)) + "</title></rect>";
      svg += '<text class="axis-text" x="' + (m.left + slot * i + slot / 2).toFixed(1) + '" y="' + (height - 8) + '" text-anchor="middle">' + esc(labels[i]) + "</text>";
    });
    svg += "</svg>";
    container.innerHTML = svg;
  }

  function renderDonut(container, cfg) {
    const items = cfg.items || [];
    const total = items.reduce(function (sum, item) { return sum + item.value; }, 0) || 1;
    const r = 56;
    const circ = 2 * Math.PI * r;
    let offset = 0;
    let svg = '<svg viewBox="0 0 160 160" role="img" aria-label="' + esc(cfg.ariaLabel || "环形占比图") + '" xmlns="' + NS + '">';
    svg += '<circle cx="80" cy="80" r="' + r + '" fill="none" stroke="#e8f1f9" stroke-width="14"/>';
    items.forEach(function (item, i) {
      const fraction = item.value / total;
      const length = fraction * circ;
      const color = item.color || PALETTE[i % PALETTE.length];
      svg += '<circle cx="80" cy="80" r="' + r + '" fill="none" stroke="' + color + '" stroke-width="14" stroke-dasharray="' + length.toFixed(2) + " " + (circ - length).toFixed(2) + '" stroke-dashoffset="' + (-offset).toFixed(2) + '" transform="rotate(-90 80 80)"><title>' + esc(item.label + "：" + item.value + "%") + "</title></circle>";
      offset += length;
    });
    svg += '<text x="80" y="77" text-anchor="middle" fill="#0c2036" font-family="Bahnschrift, Segoe UI, sans-serif" font-size="17" font-weight="600">' + esc(cfg.centerLabel || "") + "</text>";
    svg += '<text x="80" y="94" text-anchor="middle" fill="#4a667f" font-family="Microsoft YaHei, sans-serif" font-size="10">' + esc(cfg.centerSub || "") + "</text>";
    svg += "</svg>";
    container.innerHTML = svg;
  }

  function truncate(str, max) {
    const s = String(str);
    return s.length > max ? s.slice(0, max - 1) + "…" : s;
  }

  function renderHbar(container, cfg, width) {
    const items = cfg.items || [];
    const rowH = 30;
    const height = items.length * rowH + 8;
    const max = Math.max.apply(null, items.map(function (i) { return i.value; })) || 1;
    const labelW = Math.min(116, width * 0.34);
    const valueW = 70;
    const trackX = labelW + 10;
    const trackW = Math.max(40, width - trackX - valueW - 4);
    let svg = '<svg viewBox="0 0 ' + width + " " + height + '" role="img" aria-label="' + esc(cfg.ariaLabel || "排行图") + '" xmlns="' + NS + '">';
    items.forEach(function (item, i) {
      const y = i * rowH + 4;
      const barW = Math.max(4, (item.value / max) * trackW);
      const color = cfg.color ? cfg.color : PALETTE[i % PALETTE.length];
      const opacity = (1 - i * 0.11).toFixed(2);
      svg += '<text x="0" y="' + (y + 14) + '" fill="#1b3a54" font-family="Microsoft YaHei, sans-serif" font-size="11.5">' + esc(truncate(item.label, 13)) + "</text>";
      svg += '<rect x="' + trackX.toFixed(1) + '" y="' + (y + 3) + '" width="' + trackW.toFixed(1) + '" height="8" rx="4" fill="#eaf2f9"/>';
      svg += '<rect x="' + trackX.toFixed(1) + '" y="' + (y + 3) + '" width="' + barW.toFixed(1) + '" height="8" rx="4" fill="' + color + '" opacity="' + opacity + '"><title>' + esc(item.label + "：" + item.display) + "</title></rect>";
      svg += '<text x="' + (width - 2) + '" y="' + (y + 14) + '" text-anchor="end" fill="#3d5972" font-family="Bahnschrift, Segoe UI, sans-serif" font-size="11.5">' + esc(item.display) + "</text>";
    });
    svg += "</svg>";
    container.innerHTML = svg;
  }

  function renderChart(container) {
    const id = container.getAttribute("data-chart");
    const cfg = window.CG_CHARTS && window.CG_CHARTS[id];
    if (!cfg) return;
    const width = Math.max(220, Math.round(container.clientWidth || 520));
    const height = Number(container.getAttribute("data-height") || 210);
    if (cfg.type === "line") renderLine(container, cfg, width, height);
    else if (cfg.type === "bar") renderBar(container, cfg, width, height);
    else if (cfg.type === "spark") renderSpark(container, cfg, width, height);
    else if (cfg.type === "donut") renderDonut(container, cfg);
    else if (cfg.type === "hbar") renderHbar(container, cfg, width);
  }

  function renderAll() {
    document.querySelectorAll("[data-chart]").forEach(renderChart);
  }

  window.CGCharts = { renderAll: renderAll, render: renderChart };

  let resizeTimer = null;
  window.addEventListener("resize", function () {
    if (resizeTimer) window.clearTimeout(resizeTimer);
    resizeTimer = window.setTimeout(function () {
      resizeTimer = null;
      renderAll();
    }, 150);
  });

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () {
      window.requestAnimationFrame(renderAll);
    });
  } else {
    window.requestAnimationFrame(renderAll);
  }
})();
