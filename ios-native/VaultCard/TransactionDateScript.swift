import Foundation

extension GiftCardMallBridge {
    static func transactionDateScript(fromDate: Date, calendar: Calendar = .current) -> String {
        let year = calendar.component(.year, from: fromDate)
        let month = calendar.component(.month, from: fromDate)
        let day = calendar.component(.day, from: fromDate)

        return """
        (() => {
          if (window.__vaultCardTransactionDateAutomationInstalled) { return; }
          window.__vaultCardTransactionDateAutomationInstalled = true;

          const fromDate = { year: \(year), month: \(month), day: \(day) };
          const initializedInputs = new WeakSet();
          const clickedForms = new WeakSet();
          let stopped = false;
          let searchClicked = false;
          let processScheduled = false;
          let readinessTimer = null;
          let transactionTabTimer = null;
          let transactionTabResolved = false;
          let observer = null;

          const dateForField = field => {
            const yearText = String(fromDate.year).padStart(4, '0');
            const monthText = String(fromDate.month).padStart(2, '0');
            const dayText = String(fromDate.day).padStart(2, '0');
            if ((field.type || '').toLowerCase() === 'date') {
              return yearText + '-' + monthText + '-' + dayText;
            }

            const format = (field.getAttribute('placeholder') || 'MM/dd/yyyy').trim().toLowerCase();
            if (format === 'dd/mm/yyyy') { return dayText + '/' + monthText + '/' + yearText; }
            if (format === 'dd.mm.yyyy') { return dayText + '.' + monthText + '.' + yearText; }
            return monthText + '/' + dayText + '/' + yearText;
          };

          const setNativeInputValue = (field, value) => {
            const descriptor = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
            if (descriptor && descriptor.set) { descriptor.set.call(field, value); }
            else { field.value = value; }
            field.dispatchEvent(new Event('input', { bubbles: true }));
            field.dispatchEvent(new Event('change', { bubbles: true }));
            field.dispatchEvent(new Event('blur'));
          };

          const cleanup = () => {
            if (stopped) { return; }
            stopped = true;
            if (readinessTimer !== null) { clearTimeout(readinessTimer); readinessTimer = null; }
            if (transactionTabTimer !== null) { clearTimeout(transactionTabTimer); transactionTabTimer = null; }
            if (observer) { observer.disconnect(); observer = null; }
            ['pointerdown', 'touchstart', 'keydown', 'beforeinput', 'input', 'change', 'click', 'submit']
              .forEach(type => document.removeEventListener(type, onUserInteraction, true));
          };

          function onUserInteraction(event) {
            if (stopped || searchClicked) { return; }
            const target = event.target;
            if (!target || typeof target.closest !== 'function') { return; }
            if (event.isTrusted && target.closest('form.date-form, #startDate, #End, #btn-search-transaction')) {
              cleanup();
              return;
            }
            const tabControl = tabControlForTarget(target);
            if (event.isTrusted && tabControl && !isTransactionsTab(tabControl)) { cleanup(); }
          }

          const buttonIsReady = button => button
            && button.isConnected
            && button.disabled !== true
            && button.getAttribute('aria-disabled') !== 'true';

          const isElementVisible = element => element
            && element.isConnected
            && element.getClientRects().length > 0
            && window.getComputedStyle(element).visibility !== 'hidden';

          const knownTransactionTargets = new Set([
            'transaction', 'transactions', 'transactiontab', 'transactionstab',
            'tabtransaction', 'tabtransactions', 'transactionhistory', 'transactionshistory',
            'transactionpanel', 'transactionspanel', 'transactionpane', 'transactionspane',
            'transactioncontent', 'transactionscontent'
          ]);
          const normalizeTargetId = value => String(value || '').replace(/^#/, '').toLowerCase().replace(/[^a-z0-9]/g, '');
          const tabControls = () => Array.from(document.querySelectorAll(
            '[role="tab"], [data-bs-toggle="tab"], [data-toggle="tab"], .nav-tabs a, .nav-tabs button'
          ));
          const isSemanticTabControl = control => {
            if (!control) { return false; }
            if ((control.getAttribute('role') || '').toLowerCase() === 'tab'
                || (control.getAttribute('data-bs-toggle') || '').toLowerCase() === 'tab'
                || (control.getAttribute('data-toggle') || '').toLowerCase() === 'tab') { return true; }
            if (!control.closest('.nav-tabs')) { return false; }
            if (control.matches('a')) {
              return /^#[^\\s]+$/.test(control.getAttribute('href') || '')
                || !!control.getAttribute('data-bs-target') || !!control.getAttribute('data-target');
            }
            return control.matches('button') && (control.getAttribute('type') || '').toLowerCase() === 'button';
          };
          const tabTargetIds = control => {
            const ids = (control.getAttribute('aria-controls') || '').split(/\\s+/).filter(Boolean);
            const href = control.getAttribute('href') || '';
            if (/^#[^\\s]+$/.test(href)) { ids.push(href.slice(1)); }
            const target = control.getAttribute('data-bs-target') || control.getAttribute('data-target') || '';
            if (/^#[^\\s]+$/.test(target)) { ids.push(target.slice(1)); }
            return ids;
          };
          const tabIdentifiers = control => control.id ? tabTargetIds(control).concat(control.id) : tabTargetIds(control);
          const isTransactionsTab = control => {
            if (!isSemanticTabControl(control)) { return false; }
            const label = (control.getAttribute('aria-label') || control.textContent || '').trim().replace(/\\s+/g, ' ').toLowerCase();
            return label === 'transactions' || tabIdentifiers(control).some(id => knownTransactionTargets.has(normalizeTargetId(id)));
          };
          const tabControlForTarget = target => {
            const control = target.closest('[role="tab"], [data-bs-toggle="tab"], [data-toggle="tab"], .nav-tabs a, .nav-tabs button');
            return isSemanticTabControl(control) ? control : null;
          };
          const tabIsEnabled = control => control
            && control.disabled !== true
            && control.getAttribute('aria-disabled') !== 'true'
            && !control.classList.contains('disabled')
            && !(control.closest('li') && control.closest('li').classList.contains('disabled'));
          const tabIsActive = control => {
            const active = element => element && (
              element.classList.contains('active')
              || element.classList.contains('selected')
              || element.getAttribute('aria-selected') === 'true'
              || element.getAttribute('aria-current') === 'page'
            );
            if (active(control) || active(control.closest('li'))) { return true; }
            return tabTargetIds(control).some(id => {
              const panel = document.getElementById(id);
              return panel !== control && (active(panel) || isElementVisible(panel));
            });
          };
          const activateTransactionsTabIfNeeded = () => {
            if (transactionTabResolved || stopped || searchClicked) { return; }
            const visibleTabs = tabControls().filter(control => isTransactionsTab(control)
              && tabIsEnabled(control) && isElementVisible(control));
            if (visibleTabs.length === 0) { return; }
            transactionTabResolved = true;
            const activeTab = visibleTabs.find(tabIsActive);
            if (!activeTab) {
              visibleTabs[0].click();
              try {
                window.webkit.messageHandlers.\(handlerName).postMessage({
                  namespace: '\(handlerName)', parserVersion: \(parserVersion),
                  pageHost: window.location.hostname, kind: 'transactionsTabSelected'
                });
              } catch (_) {}
            }
          };

          const formIsReady = (form, fromField, button) => {
            if (!form || !form.isConnected || !isElementVisible(fromField) || !isElementVisible(button)) { return false; }
            const style = window.getComputedStyle(form);
            return style.display !== 'none'
              && style.visibility !== 'hidden'
              && typeof form.checkValidity === 'function'
              && form.checkValidity();
          };

          const findTransactionForm = () => {
            const fromField = document.querySelector('#startDate');
            const endField = document.querySelector('#End');
            if (!(fromField instanceof HTMLInputElement) || !(endField instanceof HTMLInputElement)) { return null; }
            const form = fromField.closest('form.date-form');
            if (!form || !form.contains(endField)) { return null; }
            const searchButton = form.querySelector('#btn-search-transaction');
            if (!searchButton || searchButton.form !== form) { return null; }
            return { form, fromField, searchButton };
          };

          const processTransactionForm = () => {
            if (stopped || searchClicked) { return; }
            const transactionForm = findTransactionForm();
            if (!transactionForm) { activateTransactionsTabIfNeeded(); return; }

            const { form, fromField, searchButton } = transactionForm;
            if (!isElementVisible(form) || !isElementVisible(fromField) || !isElementVisible(searchButton)) {
              activateTransactionsTabIfNeeded();
              return;
            }
            transactionTabResolved = true;
            const expectedValue = dateForField(fromField);
            if (!initializedInputs.has(fromField)) {
              initializedInputs.add(fromField);
              setNativeInputValue(fromField, expectedValue);
            }

            if (fromField.value !== expectedValue || !buttonIsReady(searchButton)
                || !formIsReady(form, fromField, searchButton)
                || clickedForms.has(form) || readinessTimer !== null) { return; }

            // Let Angular process the native input/change events before checking the
            // button again. If validation remains pending, DOM mutations will retry.
            readinessTimer = setTimeout(() => {
              readinessTimer = null;
              if (stopped || searchClicked) { return; }
              const current = findTransactionForm();
              if (!current || current.form !== form || current.fromField !== fromField
                  || current.fromField.value !== expectedValue || !buttonIsReady(current.searchButton)
                  || !formIsReady(current.form, current.fromField, current.searchButton)
                  || clickedForms.has(form)) { return; }
              searchClicked = true;
              clickedForms.add(form);
              current.searchButton.click();
              cleanup();
            }, 250);
          };

          const scheduleProcess = () => {
            if (stopped || searchClicked || processScheduled) { return; }
            processScheduled = true;
            requestAnimationFrame(() => {
              processScheduled = false;
              processTransactionForm();
            });
          };

          ['pointerdown', 'touchstart', 'keydown', 'beforeinput', 'input', 'change', 'click', 'submit']
            .forEach(type => document.addEventListener(type, onUserInteraction, true));

          observer = new MutationObserver(scheduleProcess);
          observer.observe(document.documentElement || document, {
            childList: true,
            subtree: true,
            attributes: true,
            attributeFilter: ['disabled', 'aria-disabled', 'aria-selected', 'aria-controls', 'class', 'placeholder', 'href', 'role', 'data-bs-toggle', 'data-toggle', 'data-bs-target', 'data-target', 'hidden', 'style']
          });
          // Allow the issuer login/challenge workflow the same two-minute window as autofill.
          transactionTabTimer = setTimeout(cleanup, 120000);
          processTransactionForm();
        })();
        """
    }
}
