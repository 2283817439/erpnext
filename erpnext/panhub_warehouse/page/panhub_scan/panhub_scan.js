frappe.pages['panhub-scan'].on_page_load = function (wrapper) {
  const page = frappe.ui.make_app_page({
    parent: wrapper,
    title: 'PDA扫码测试',
    single_column: true
  });
  const $body = $(page.body);
  $body.html(`
    <div style="max-width:640px">
      <p class="text-muted">光标保持在输入框，扫码枪扫托盘码、批次、物料条码或库位，回车自动查询。</p>
      <input id="scan-code" class="form-control" placeholder="扫码或输入编码后回车" autocomplete="off">
      <div id="scan-result" style="margin-top:12px"></div>
      <ul id="scan-log" class="list-unstyled" style="margin-top:12px"></ul>
    </div>`);
  const $input = $body.find('#scan-code');
  const focus = () => setTimeout(() => $input.focus(), 50);
  focus();
  $input.on('blur', focus);
  $input.on('keydown', async (e) => {
    if (e.key !== 'Enter') return;
    const code = $input.val().trim();
    if (!code) return;
    $input.val('');
    $body.find('#scan-log').prepend(
      `<li>${new Date().toLocaleTimeString('zh-CN')} · ${frappe.utils.escape_html(code)}</li>`);
    try {
      const r = await frappe.call({
        method: 'erpnext.panhub_warehouse.pda_api.pda_lookup',
        args: { code }
      });
      const d = r.message || {};
      $body.find('#scan-result').html(d.found
        ? `<div class="alert alert-success">找到${{batch:'批次',item:'物料',warehouse:'库位'}[d.code_type] || ''}：${frappe.utils.escape_html(d.item_name || d.warehouse_name || d.code)}</div>`
        : `<div class="alert alert-warning">未找到：${frappe.utils.escape_html(code)}</div>`);
    } catch (err) {
      $body.find('#scan-result').html('<div class="alert alert-danger">查询失败，看浏览器控制台</div>');
    }
    focus();
  });
};
