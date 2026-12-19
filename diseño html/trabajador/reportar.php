<?php
require __DIR__ . '/../app/guard.php';
inicio(['trabajador'], 'Reportar');
?>

<div class="page-head">
  <div>
    <span class="eyebrow">Imprevisto</span>
    <h1>Reportar</h1>
    <p class="sub">Si algo te impide trabajar, avísale al administrador desde aquí. No necesitas señal para empezar.</p>
  </div>
</div>

<form data-demo-form="Imprevisto guardado en el teléfono (demostración). Se enviará al administrador al recuperar señal." class="grid">
  <section class="card">
    <div class="form-section-head"><span class="step-n">1</span><div><h2>¿Dónde estás?</h2><p class="muted small">Se toma la ubicación del teléfono.</p></div></div>
    <div class="field mt-16">
      <label for="r-empresa">Empresa o lugar</label>
      <select class="select" id="r-empresa">
        <option value="">Selecciona…</option>
        <?php foreach (empresas() as $em): if ($em['por_validar']) continue; ?><option><?= e($em['nombre']) ?></option><?php endforeach; ?>
        <option>Otro lugar (no está en la lista)</option>
      </select>
      <span class="hint">Si no está en la lista, escríbelo en la descripción. El administrador lo dará de alta.</span>
    </div>
    <div class="alert info mt-12"><?= icon('pin') ?><span>Se adjunta la ubicación aproximada y la hora del reporte.</span></div>
  </section>

  <section class="card">
    <div class="form-section-head"><span class="step-n">2</span><div><h2>¿Qué pasó?</h2><p class="muted small">Con tus palabras. No hay respuestas incorrectas.</p></div></div>
    <div class="grid mt-16">
      <div class="field"><label for="r-tipo">Tipo</label><select class="select" id="r-tipo"><option>No pude entrar al lugar</option><option>Falta material o equipo</option><option>El trabajo es distinto a lo descrito</option><option>Problema de seguridad</option><option>Otro</option></select></div>
      <div class="field"><label for="r-desc">Descripción</label><textarea class="textarea" id="r-desc" placeholder="Ej. El encargado no estaba y no dejaron llave del cuarto de equipo." required></textarea></div>
      <div class="field"><label>Foto <span class="muted small">(opcional)</span></label><div class="media" style="min-height:140px"><?= icon('camera') ?><span>Tocar para tomar foto con GPS</span></div></div>
    </div>
  </section>

  <div class="sticky-actions">
    <button class="btn pri block" type="submit"><?= icon('send') ?>Enviar reporte</button>
  </div>
</form>

<?php fin(); ?>
