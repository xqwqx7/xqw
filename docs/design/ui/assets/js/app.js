/* 辰光 Agent · Prototype interactions */
(function () {
  "use strict";

  const ROLE_STORAGE_KEY = "cg-prototype-role";
  const ALL_READ = ["user:read", "role:read", "permission:read", "provider:read", "model:read", "prompt:read", "knowledge:read", "tool:read", "agent:read"];
  const OPERATOR_PERMISSIONS = [
    "provider:create", "provider:read", "provider:update", "provider:delete", "provider:test",
    "model:create", "model:read", "model:update", "model:delete", "model:test",
    "prompt:create", "prompt:read", "prompt:update", "prompt:delete", "prompt:publish", "prompt:rollback",
    "knowledge:create", "knowledge:read", "knowledge:update", "knowledge:delete", "knowledge:upload", "knowledge:test",
    "tool:create", "tool:read", "tool:update", "tool:delete", "tool:test",
    "agent:create", "agent:read", "agent:update", "agent:delete", "agent:publish", "agent:test", "agent:rollback"
  ];

  const ROLE_PROFILES = {
    superadmin: {
      name: "系统管理员",
      email: "admin@example.com",
      label: "超级管理员",
      avatar: "管",
      isSuperuser: true,
      permissions: null
    },
    admin: {
      name: "陈曦",
      email: "chenxi@example.com",
      label: "管理员 · admin",
      avatar: "陈",
      permissions: "all"
    },
    operator: {
      name: "李沐",
      email: "limu@example.com",
      label: "运营人员 · operator",
      avatar: "李",
      permissions: OPERATOR_PERMISSIONS
    },
    viewer: {
      name: "周宁",
      email: "zhouning@example.com",
      label: "只读用户 · viewer",
      avatar: "周",
      permissions: ALL_READ
    }
  };

  let currentRole = "superadmin";

  function getRoleFromLocation() {
    const params = new URLSearchParams(window.location.search);
    const fromQuery = params.get("role");
    if (fromQuery && ROLE_PROFILES[fromQuery]) return fromQuery;
    try {
      const saved = window.localStorage.getItem(ROLE_STORAGE_KEY);
      if (saved && ROLE_PROFILES[saved]) return saved;
    } catch (err) {
      /* localStorage may be unavailable on file:// */
    }
    return "superadmin";
  }

  function hasPermission(code) {
    if (!code) return true;
    const profile = ROLE_PROFILES[currentRole] || ROLE_PROFILES.superadmin;
    if (profile.isSuperuser || profile.permissions === "all") return true;
    return (profile.permissions || []).indexOf(code) !== -1;
  }

  function applyRole(role, shouldStore) {
    if (!ROLE_PROFILES[role]) role = "superadmin";
    currentRole = role;
    if (shouldStore) {
      try { window.localStorage.setItem(ROLE_STORAGE_KEY, role); } catch (err) { /* noop */ }
    }
    const profile = ROLE_PROFILES[role];

    document.body.setAttribute("data-role", role);
    document.querySelectorAll("[data-role-name]").forEach(function (el) { el.textContent = profile.name; });
    document.querySelectorAll("[data-role-email]").forEach(function (el) { el.textContent = profile.email; });
    document.querySelectorAll("[data-role-avatar]").forEach(function (el) { el.textContent = profile.avatar; });
    document.querySelectorAll("[data-role-label]").forEach(function (el) { el.textContent = profile.label; });

    const switcher = document.getElementById("role-switcher");
    if (switcher) switcher.value = role;

    document.querySelectorAll("[data-permission]").forEach(function (el) {
      const permitted = hasPermission(el.getAttribute("data-permission"));
      el.classList.toggle("is-hidden", !permitted);
      if (el.tagName === "A") el.setAttribute("aria-hidden", permitted ? "false" : "true");
    });

    document.querySelectorAll("[data-nav-group]").forEach(function (group) {
      const items = Array.from(group.querySelectorAll(".nav-item, .nav-sub .nav-item"));
      const anyVisible = items.some(function (item) { return !item.classList.contains("is-hidden"); });
      group.classList.toggle("is-hidden", !anyVisible);
    });

    const pagePermission = document.body.getAttribute("data-page-permission");
    const forbidden = document.querySelector(".forbidden");
    const pageContent = document.querySelector(".page-content");
    if (pagePermission && forbidden) {
      const permitted = hasPermission(pagePermission);
      forbidden.hidden = permitted;
      if (pageContent) pageContent.classList.toggle("is-hidden", !permitted);
      document.body.classList.toggle("is-forbidden", !permitted);
    }
  }

  /* ---------- Toasts ---------- */

  function showToast(title, meta, variant) {
    const stack = document.getElementById("toast-stack");
    if (!stack) return;
    const toast = document.createElement("div");
    toast.className = "toast" + (variant === "ok" ? " toast--ok" : variant === "warn" ? " toast--warn" : "");
    toast.setAttribute("role", "status");
    const iconName = variant === "ok" ? "check-circle" : variant === "warn" ? "alert-triangle" : "info";
    toast.innerHTML =
      '<span class="icon" data-icon="' + iconName + '"></span>' +
      '<div class="toast-copy"><div class="toast-title">' + escapeHtml(title) + "</div>" +
      (meta ? '<div class="toast-meta">' + escapeHtml(meta) + "</div>" : "") +
      "</div>" +
      '<button class="toast-close" type="button" aria-label="关闭提示"><span class="icon" data-icon="x"></span></button>';
    stack.appendChild(toast);
    if (window.renderIcons) window.renderIcons(toast);
    const close = function () { if (toast.parentNode) toast.parentNode.removeChild(toast); };
    toast.querySelector(".toast-close").addEventListener("click", close);
    window.setTimeout(close, variant === "warn" ? 5200 : 3200);
  }

  function escapeHtml(str) {
    return String(str == null ? "" : str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function showPermissionDenied() {
    showToast("无权限执行此操作", "403 · 当前角色缺少所需权限码，token 保持不变", "warn");
  }

  const WRITE_TOAST_RE = /已删除|已停用|已启用|已撤销|已回滚|已发布|已保存|已创建|已更新|已复制为草稿|已提交|已生成|已修改|已清空|已确认|删除|停用|启用|撤销|回滚|发布|保存|创建|更新|重置|导入|停止|启动|测试|导出|恢复|撤回|放弃|暂停/;

  /* ---------- Modals ---------- */

  let modalStack = [];

  function getModalFocusable(modal) {
    return Array.from(modal.querySelectorAll('a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])'))
      .filter(function (el) { return !el.hidden && el.offsetParent !== null; });
  }

  function updatePermCount(modal) {
    const boxes = Array.from(modal.querySelectorAll("input[data-perm-code]"));
    if (!boxes.length) return;
    const checked = boxes.filter(function (box) { return box.checked; }).length;
    modal.querySelectorAll("[data-perm-count]").forEach(function (el) {
      el.textContent = "已选 " + checked + " / " + boxes.length + " 个权限码";
    });
    modal.querySelectorAll("[data-perm-group]").forEach(function (master) {
      const group = master.closest(".perm-group");
      const kids = group ? Array.from(group.querySelectorAll("input[data-perm-code]")) : [];
      const on = kids.filter(function (box) { return box.checked; }).length;
      master.checked = kids.length > 0 && on === kids.length;
      master.indeterminate = on > 0 && on < kids.length;
    });
  }

  function configurePermModal(modal, roleCode) {
    const boxes = Array.from(modal.querySelectorAll("input[data-perm-code]"));
    if (!boxes.length) return;
    const perms = roleCode === "operator" ? OPERATOR_PERMISSIONS : roleCode === "viewer" ? ALL_READ : null;
    boxes.forEach(function (box) {
      box.checked = !perms || perms.indexOf(box.getAttribute("data-perm-code")) !== -1;
    });
    updatePermCount(modal);
  }

  function openModal(id, trigger) {
    const modal = document.getElementById(id);
    if (!modal) return;
    if (trigger) {
      const name = trigger.getAttribute("data-name");
      if (name) {
        modal.querySelectorAll("[data-modal-name]").forEach(function (el) { el.textContent = name; });
      }
      const roleCode = trigger.getAttribute("data-role-code");
      if (roleCode) {
        const roleLabel = trigger.getAttribute("data-role-label") || roleCode;
        modal.querySelectorAll("[data-modal-role-name]").forEach(function (el) { el.textContent = roleLabel; });
        configurePermModal(modal, roleCode);
      }
      const user = trigger.getAttribute("data-user");
      if (user) {
        modal.querySelectorAll("[data-modal-user-name]").forEach(function (el) { el.textContent = user; });
        modal.querySelectorAll("[data-modal-user-avatar]").forEach(function (el) { el.textContent = user.slice(0, 1); });
        const email = trigger.getAttribute("data-email");
        const roles = trigger.getAttribute("data-roles");
        if (email || roles) {
          modal.querySelectorAll("[data-modal-user-sub]").forEach(function (el) {
            el.textContent = (email || "") + (roles ? " · 当前角色 " + roles : "");
          });
        }
      }
    }
    modalStack.push({ modal: modal, previous: document.activeElement });
    modal.hidden = false;
    document.body.style.overflow = "hidden";
    const first = getModalFocusable(modal)[0] || modal.querySelector("button");
    if (first) window.setTimeout(function () { first.focus(); }, 30);
  }

  function closeModal(modal) {
    if (!modal) return;
    modal.hidden = true;
    let previous = null;
    const idx = modalStack.findIndex(function (item) { return item.modal === modal; });
    if (idx !== -1) {
      previous = modalStack[idx].previous;
      modalStack.splice(idx, 1);
    }
    if (!document.querySelector(".modal:not([hidden])")) document.body.style.overflow = "";
    if (previous && typeof previous.focus === "function") previous.focus();
  }

  function closeAllModals() {
    document.querySelectorAll(".modal:not([hidden])").forEach(closeModal);
  }

  /* ---------- Dropdowns ---------- */

  function closeDropdowns(except) {
    document.querySelectorAll(".dropdown-panel:not([hidden])").forEach(function (panel) {
      if (panel !== except) panel.hidden = true;
    });
  }

  /* ---------- Table filtering ---------- */

  function applyTableFilters(tableId) {
    const table = document.getElementById(tableId);
    if (!table) return;
    const search = document.querySelector('[data-table-filter="' + tableId + '"]');
    const selects = Array.from(document.querySelectorAll('[data-table-select="' + tableId + '"]'));
    const keyword = search ? search.value.trim().toLowerCase() : "";
    let visible = 0;
    table.querySelectorAll("tbody tr[data-search]").forEach(function (row) {
      const haystack = (row.getAttribute("data-search") || row.textContent || "").toLowerCase();
      const matchKeyword = !keyword || haystack.indexOf(keyword) !== -1;
      const matchSelects = selects.every(function (select) {
        const value = select.value;
        if (value === "all") return true;
        const field = select.getAttribute("data-filter-field") || "status";
        const localized = row.getAttribute("data-filter-" + field);
        const rowValue = localized !== null ? localized : (row.getAttribute("data-status") || "");
        return rowValue === value;
      });
      const show = matchKeyword && matchSelects;
      row.classList.toggle("is-hidden", !show);
      if (show) visible += 1;
    });
    table.querySelectorAll("tbody tr.table-empty-row").forEach(function (row) {
      row.classList.toggle("is-hidden", visible !== 0);
    });
    document.querySelectorAll('[data-table-count="' + tableId + '"]').forEach(function (el) {
      el.textContent = String(visible);
    });
  }

  /* ---------- Card filtering (knowledge bases) ---------- */

  function applyCardFilters(gridId) {
    const grid = document.getElementById(gridId);
    if (!grid) return;
    const search = document.querySelector('[data-card-filter="' + gridId + '"]');
    const select = document.querySelector('[data-card-select="' + gridId + '"]');
    const keyword = search ? search.value.trim().toLowerCase() : "";
    const status = select ? select.value : "all";
    let visible = 0;
    grid.querySelectorAll("[data-search]").forEach(function (card) {
      const haystack = (card.getAttribute("data-search") || card.textContent || "").toLowerCase();
      const cardStatus = card.getAttribute("data-status") || "";
      const show = (!keyword || haystack.indexOf(keyword) !== -1) && (status === "all" || cardStatus === status);
      card.classList.toggle("is-hidden", !show);
      if (show) visible += 1;
    });
    const empty = document.querySelector('[data-card-empty="' + gridId + '"]');
    if (empty) empty.classList.toggle("is-hidden", visible !== 0);
  }

  /* ---------- Forms ---------- */

  function validateForm(form) {
    let valid = true;
    form.querySelectorAll("[required]").forEach(function (input) {
      const field = input.closest(".field");
      const value = (input.value || "").trim();
      const ok = value.length > 0;
      if (field) field.classList.toggle("has-error", !ok);
      if (!ok) valid = false;
    });
    return valid;
  }

  function initLoginForm(form) {
    const captchaBox = document.querySelector(".captcha-box");
    const captchaInput = form.querySelector('input[name="captcha_code"]');
    const refresh = function () {
      const chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
      let code = "";
      for (let i = 0; i < 4; i++) code += chars.charAt(Math.floor(Math.random() * chars.length));
      if (captchaBox) captchaBox.textContent = code;
      if (captchaInput) {
        captchaInput.value = "";
        const field = captchaInput.closest(".field");
        if (field) field.classList.remove("has-error");
      }
    };
    const refreshBtn = document.querySelector('[data-action="refresh-captcha"]');
    if (refreshBtn) refreshBtn.addEventListener("click", function (e) { e.preventDefault(); refresh(); });
    if (captchaBox) captchaBox.addEventListener("click", refresh);
    if (captchaBox) captchaBox.addEventListener("keydown", function (e) {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        refresh();
      }
    });

    const demoBtn = document.querySelector('[data-action="fill-demo"]');
    if (demoBtn) {
      demoBtn.addEventListener("click", function (e) {
        e.preventDefault();
        const u = form.querySelector('input[name="username"]');
        const p = form.querySelector('input[name="password"]');
        if (u) u.value = "admin";
        if (p) p.value = "123456";
        if (captchaBox && captchaInput) captchaInput.value = captchaBox.textContent.trim();
        form.querySelectorAll(".field.has-error").forEach(function (f) { f.classList.remove("has-error"); });
      });
    }

    form.addEventListener("submit", function (e) {
      e.preventDefault();
      const valid = validateForm(form);
      const expected = captchaBox ? captchaBox.textContent.trim().toUpperCase() : "";
      const entered = captchaInput ? captchaInput.value.trim().toUpperCase() : "";
      const captchaField = captchaInput ? captchaInput.closest(".field") : null;
      const captchaOk = expected && entered === expected;
      if (captchaField) captchaField.classList.toggle("has-error", !captchaOk);
      if (!valid || !captchaOk) {
        showToast("请检查登录信息", captchaOk ? "用户名和密码不能为空" : "验证码不正确，请重新输入", "warn");
        return;
      }
      const usernameInput = form.querySelector('input[name="username"]');
      const passwordInput = form.querySelector('input[name="password"]');
      const username = usernameInput ? usernameInput.value.trim() : "";
      const password = passwordInput ? passwordInput.value : "";
      if (username === "zhaoliu" || username === "disabled") {
        const field = usernameInput ? usernameInput.closest(".field") : null;
        if (field) {
          field.classList.add("has-error");
          const err = field.querySelector(".field-error");
          if (err) err.textContent = "账号已被禁用，请联系管理员";
        }
        showToast("账号已被禁用", "该账号已被管理员禁用，请联系管理员或使用其他演示账号", "warn");
        return;
      }
      if (username !== "admin" || password !== "123456") {
        const field = passwordInput ? passwordInput.closest(".field") : null;
        if (field) {
          field.classList.add("has-error");
          const err = field.querySelector(".field-error");
          if (err) err.textContent = "用户名或密码错误";
        }
        showToast("用户名或密码错误", "演示账号为 admin / 123456，请检查后重试", "warn");
        return;
      }
      const btn = form.querySelector('button[type="submit"]');
      if (btn) { btn.disabled = true; btn.textContent = "正在登录…"; }
      window.setTimeout(function () { window.location.href = "dashboard.html"; }, 360);
    });
  }

  /* ---------- Initialisation ---------- */

  function init() {
    const body = document.body;

    currentRole = getRoleFromLocation();
    const queryRole = new URLSearchParams(window.location.search).get("role");
    applyRole(currentRole, !!(queryRole && ROLE_PROFILES[queryRole]));

    const switcher = document.getElementById("role-switcher");
    if (switcher) {
      switcher.addEventListener("change", function () {
        applyRole(switcher.value, true);
        const profile = ROLE_PROFILES[switcher.value];
        showToast("已切换角色视图", "当前权限： " + profile.label, "ok");
      });
    }

    body.addEventListener("click", function (e) {
      const modalOpen = e.target.closest("[data-modal-open]");
      if (modalOpen) {
        e.preventDefault();
        openModal(modalOpen.getAttribute("data-modal-open"), modalOpen);
        return;
      }
      const modalClose = e.target.closest("[data-modal-close]");
      if (modalClose) {
        e.preventDefault();
        closeModal(modalClose.closest(".modal"));
        if (!modalClose.hasAttribute("data-action")) return;
      }
      if (e.target.classList && e.target.classList.contains("modal-backdrop")) {
        closeModal(e.target.closest(".modal"));
        return;
      }
      const dropdownToggle = e.target.closest("[data-dropdown-toggle]");
      if (dropdownToggle) {
        e.preventDefault();
        const target = document.getElementById(dropdownToggle.getAttribute("data-dropdown-toggle"));
        if (target) {
          const willOpen = target.hidden;
          closeDropdowns(target);
          target.hidden = !willOpen;
          dropdownToggle.setAttribute("aria-expanded", willOpen ? "true" : "false");
        }
        return;
      }
      if (!e.target.closest(".dropdown")) closeDropdowns(null);

      const actionEl = e.target.closest("[data-action]");
      if (actionEl) {
        const action = actionEl.getAttribute("data-action");
        if (action === "toggle-sidebar") {
          e.preventDefault();
          body.classList.toggle("is-collapsed");
          window.setTimeout(function () { if (window.CGCharts) window.CGCharts.renderAll(); }, 200);
          return;
        }
        if (action === "logout") {
          e.preventDefault();
          window.location.href = "login.html";
          return;
        }
        if (action === "toast") {
          e.preventDefault();
          const title = actionEl.getAttribute("data-toast-title") || "操作完成";
          if (currentRole === "viewer" && WRITE_TOAST_RE.test(title)) {
            showPermissionDenied();
            return;
          }
          showToast(title, actionEl.getAttribute("data-toast-meta") || "", actionEl.getAttribute("data-toast-type") || "ok");
          return;
        }
        if (action === "perm-bulk") {
          e.preventDefault();
          const modal = actionEl.closest(".modal");
          if (modal) {
            const check = actionEl.getAttribute("data-bulk") === "all";
            modal.querySelectorAll("input[data-perm-code]").forEach(function (box) { box.checked = check; });
            updatePermCount(modal);
          }
          return;
        }
        if (action === "run-test") {
          e.preventDefault();
          if (currentRole === "viewer") {
            showPermissionDenied();
            return;
          }
          const btn = actionEl;
          const original = btn.innerHTML;
          btn.disabled = true;
          btn.innerHTML = '<span class="icon" data-icon="loader"></span>正在执行…';
          if (window.renderIcons) window.renderIcons(btn);
          window.setTimeout(function () {
            btn.disabled = false;
            btn.innerHTML = original;
            if (window.renderIcons) window.renderIcons(btn);
            const targetId = btn.getAttribute("data-result-target");
            if (targetId) {
              const target = document.getElementById(targetId);
              if (target) target.hidden = false;
            }
            showToast(btn.getAttribute("data-toast-title") || "测试已完成", btn.getAttribute("data-toast-meta") || "已返回最新结果", "ok");
            if (window.CGCharts) window.CGCharts.renderAll();
          }, 450);
          return;
        }
        if (action === "copy") {
          e.preventDefault();
          const text = actionEl.getAttribute("data-copy-text") || "";
          if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(text).then(function () { showToast("已复制到剪贴板", "", "ok"); }).catch(function () { showToast("已生成复制内容", text, "ok"); });
          } else {
            showToast("已生成复制内容", text, "ok");
          }
        }
      }
    });

    document.addEventListener("keydown", function (e) {
      if (e.key === "Tab") {
        const openModalEl = document.querySelector(".modal:not([hidden])");
        if (openModalEl) {
          const focusable = getModalFocusable(openModalEl);
          if (focusable.length) {
            const first = focusable[0];
            const last = focusable[focusable.length - 1];
            const activeInside = openModalEl.contains(document.activeElement);
            if (e.shiftKey && (document.activeElement === first || !activeInside)) {
              e.preventDefault();
              last.focus();
            } else if (!e.shiftKey && (document.activeElement === last || !activeInside)) {
              e.preventDefault();
              first.focus();
            }
          }
        }
      }
      if (e.key === "Escape") {
        closeAllModals();
        closeDropdowns(null);
      }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
        const search = document.querySelector(".topbar-search input");
        if (search) { e.preventDefault(); search.focus(); search.select(); }
      }
    });

    document.querySelectorAll(".modal").forEach(function (modal) {
      modal.addEventListener("click", function (e) {
        if (e.target.classList && e.target.classList.contains("modal-backdrop")) closeModal(modal);
      });
    });

    document.querySelectorAll('form[data-form="login"]').forEach(initLoginForm);

    document.querySelectorAll("form[data-form]").forEach(function (form) {
      form.noValidate = true;
      if (form.getAttribute("data-form") === "login") return;
      form.addEventListener("submit", function (e) {
        e.preventDefault();
        if (currentRole === "viewer") {
          showPermissionDenied();
          return;
        }
        if (!validateForm(form)) {
          showToast("请补全必填信息", "带 * 的字段不能为空", "warn");
          return;
        }
        const successTitle = form.getAttribute("data-success-title") || "已保存";
        const successMeta = form.getAttribute("data-success-meta") || "更改已同步";
        const modal = form.closest(".modal");
        if (modal) closeModal(modal);
        showToast(successTitle, successMeta, "ok");
        const redirect = form.getAttribute("data-redirect");
        if (redirect) window.setTimeout(function () { window.location.href = redirect; }, 500);
      });
    });

    document.querySelectorAll("[required]").forEach(function (input) {
      input.addEventListener("input", function () {
        const field = input.closest(".field");
        if (field && input.value.trim()) field.classList.remove("has-error");
      });
    });

    document.querySelectorAll("input[data-table-filter]").forEach(function (input) {
      input.addEventListener("input", function () { applyTableFilters(input.getAttribute("data-table-filter")); });
    });
    document.querySelectorAll("select[data-table-select]").forEach(function (select) {
      select.addEventListener("change", function () { applyTableFilters(select.getAttribute("data-table-select")); });
    });
    document.querySelectorAll("input[data-card-filter]").forEach(function (input) {
      input.addEventListener("input", function () { applyCardFilters(input.getAttribute("data-card-filter")); });
    });
    document.querySelectorAll("select[data-card-select]").forEach(function (select) {
      select.addEventListener("change", function () { applyCardFilters(select.getAttribute("data-card-select")); });
    });

    document.querySelectorAll("[data-check-all]").forEach(function (master) {
      master.addEventListener("change", function () {
        const table = document.getElementById(master.getAttribute("data-check-all"));
        if (!table) return;
        table.querySelectorAll('tbody input[type="checkbox"]').forEach(function (box) { box.checked = master.checked; });
      });
    });

    document.querySelectorAll(".modal").forEach(function (modal) {
      modal.addEventListener("change", function (e) {
        if (e.target.matches("[data-perm-group]")) {
          const group = e.target.closest(".perm-group");
          if (group) group.querySelectorAll("input[data-perm-code]").forEach(function (box) { box.checked = e.target.checked; });
          updatePermCount(modal);
        } else if (e.target.matches("input[data-perm-code]")) {
          updatePermCount(modal);
        }
      });
    });

    document.querySelectorAll("[data-progress]").forEach(function (el) {
      const value = Math.max(0, Math.min(100, Number(el.getAttribute("data-progress") || 0)));
      el.style.width = value + "%";
    });

    const globalSearch = document.querySelector("[data-global-search]");
    if (globalSearch) {
      globalSearch.addEventListener("keydown", function (e) {
        if (e.key === "Enter") {
          e.preventDefault();
          const q = globalSearch.value.trim();
          showToast("全局搜索", q ? "已检索：“" + q + "”的相关页面与资源（原型演示）" : "请输入关键词", q ? "ok" : "warn");
        }
      });
    }

    document.querySelectorAll("textarea[data-enter-send]").forEach(function (textarea) {
      textarea.addEventListener("keydown", function (e) {
        if (e.key === "Enter" && !e.shiftKey) {
          e.preventDefault();
          const box = textarea.closest(".composer-box");
          const button = box ? box.querySelector('[data-action="run-test"]') : null;
          if (button) button.click();
        }
      });
    });

    document.querySelectorAll(".page-thumb img").forEach(function (img) {
      img.addEventListener("error", function () {
        img.hidden = true;
        const thumb = img.closest(".page-thumb");
        const fallback = thumb ? thumb.querySelector(".page-thumb-fallback") : null;
        if (fallback) fallback.hidden = false;
      });
    });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }

  window.CGApp = {
    showToast: showToast,
    applyRole: applyRole,
    openModal: openModal,
    closeModal: closeModal,
    hasPermission: function () { return hasPermission.apply(null, arguments); }
  };
})();
