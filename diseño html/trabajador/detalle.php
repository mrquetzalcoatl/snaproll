<?php
require __DIR__ . '/../app/guard.php';
inicio(['trabajador'], 'Trabajo');
$a = buscar((int)($_GET['id'] ?? 0));
if (!$a || $a['trab'] !== usuario_actual()) { header('Location: hoy.php'); exit; }
$st = estado_vis($a);
[$vTxt, $vCls] = vence_info($a['limite']);
$slots = ['Antes', 'Durante', 'Después', 'Serie del equipo'];
?>

<a class="row muted small mb-12" href="hoy.php" style="width:max-content"><?= icon('back', 'i-sm') ?>Hoy</a>

<div class="page-head">
  <div style="min-width:0">
    <span class="eyebrow"><?= e(TIPOS[$a['tipo']]) ?> · #<?= (int)$a['id'] ?></span>
    <h1><?= e($a['t']) ?></h1>
    <div class="row wrap mt-8"><?= badge($st) ?><?= prio($a['prio']) ?><span class="chip <?= $vCls === 'late' ? 'warn' : '' ?>"><?= icon('clock') ?><?= e($vTxt) ?></span></div>
  </div>
</div>

<section class="card mb-16">
  <div class="between wrap mb-12">
    <div>
      <b><?= e($a['empresa']) ?> · <?= e($a['lugar']) ?></b>
      <p class="muted small"><?= e($a['dir']) ?></p>
    </div>
    <a class="btn sm" href="https://www.openstreetmap.org/search?query=<?= urlencode($a['dir']) ?>" target="_blank" rel="noopener"><?= icon('pin') ?>Cómo llegar</a>
  </div>
  <div class="map">
    <span class="map-pin"><?= icon('pin') ?></span>
    <span class="map-label"><?= icon('pin', 'i-sm') ?> <?= e($a['ref'] ?: $a['dir']) ?></span>
  </div>
</section>

<?php if ($a['nota']): ?>
  <section class="card mb-16">
    <div class="card-head"><h2>Indicaciones</h2><?= icon('file', 'i-sm muted') ?></div>
    <p class="muted" style="font-size:13.5px"><?= e($a['nota']) ?></p>
  </section>
<?php endif; ?>

<section class="card mb-16">
  <div class="card-head"><h2>Evidencias</h2><span class="muted small"><?= (int)$a['ev'] ?> de 4</span></div>
  <div class="evidence-grid">
    <?php foreach ($slots as $i => $label): ?>
      <figure class="evidence">
        <div class="media-photo"><?= $i < $a['ev'] ? icon('image') : icon('camera') ?></div>
        <figcaption><?= e($label) ?></figcaption>
      </figure>
    <?php endforeach; ?>
  </div>
  <div class="alert info mt-12"><?= icon('camera') ?><span>Solo cámara, con hora y GPS. Las fotos no se pueden borrar ni editar.</span></div>
</section>

<section class="card">
  <div class="card-head"><h2>Historial</h2><span class="muted small">No se puede editar</span></div>
  <div class="timeline">
    <div class="tl-item accent"><b>Asignada por administración</b><span><?= e(fecha_corta($a['creado'])) ?> · <?= e($a['trab']) ?></span></div>
    <?php if ($a['estado'] !== 'asignada'): ?><div class="tl-item"><b>Trabajo iniciado</b><span><?= e(fecha_corta($a['limite'])) ?> · en el lugar</span></div><?php endif; ?>
    <?php if ($a['ev']): ?><div class="tl-item ok"><b><?= (int)$a['ev'] ?> evidencias subidas</b><span>Con hora, GPS y dispositivo</span></div><?php endif; ?>
    <?php if ($a['estado'] === 'enviada'): ?><div class="tl-item warn"><b>Enviado a revisión</b><span>Esperando al administrador</span></div><?php endif; ?>
    <?php if ($a['estado'] === 'no_completada'): ?><div class="tl-item danger"><b>No se pudo completar</b><span><?= e($a['nota']) ?></span></div><?php endif; ?>
    <?php if ($a['estado'] === 'finalizada'): ?><div class="tl-item ok"><b>Finalizada</b><span>Revisada y cerrada</span></div><?php endif; ?>
  </div>
</section>

<div class="sticky-actions">
  <?php if ($a['estado'] === 'enviada'): ?>
    <span class="chip ok" style="height:38px;flex:1;justify-content:center"><?= icon('send') ?>Esperando revisión</span>
  <?php else: ?>
    <button class="btn pri grow" type="button" data-dialog-open="dlg-evidencia"><?= icon('camera') ?>Tomar evidencia</button>
    <button class="btn" type="button" data-dialog-open="dlg-enviar"><?= icon('send') ?>Enviar</button>
  <?php endif; ?>
</div>
<button class="btn danger block mt-8" type="button" data-dialog-open="dlg-no"><?= icon('x') ?>No pude completar</button>

<dialog id="dlg-evidencia">
  <form data-demo-form="Evidencia guardada en el teléfono (demostración). Se subirá al recuperar señal.">
    <div class="dialog-head"><h2>Tomar evidencia</h2><button class="icon-btn" type="button" data-dialog-close aria-label="Cerrar"><?= icon('x') ?></button></div>
    <div class="dialog-body">
      <div class="media-photo" style="min-height:190px"><?= icon('camera') ?><span class="small">Vista de cámara</span></div>
      <div class="alert info"><?= icon('pin') ?><span>Se registran hora y ubicación automáticamente. No se puede elegir una foto de la galería.</span></div>
      <div class="field"><label for="ev-tipo">Momento</label><select class="select" id="ev-tipo"><?php foreach ($slots as $s): ?><option><?= e($s) ?></option><?php endforeach; ?></select></div>
    </div>
    <div class="dialog-foot"><button class="btn ghost" type="button" data-dialog-close>Cancelar</button><button class="btn pri" type="submit"><?= icon('camera') ?>Capturar</button></div>
  </form>
</dialog>

<dialog id="dlg-enviar">
  <form data-demo-form="Reporte enviado al administrador (demostración).">
    <div class="dialog-head"><h2>Enviar reporte final</h2><button class="icon-btn" type="button" data-dialog-close aria-label="Cerrar"><?= icon('x') ?></button></div>
    <div class="dialog-body">
      <p class="muted small">Se enviarán <?= (int)$a['ev'] ?> evidencias con su hora y ubicación. El administrador revisará y cerrará el trabajo.</p>
      <div class="field"><label for="en-nota">Comentario <span class="muted small">(opcional)</span></label><textarea class="textarea" id="en-nota" placeholder="Ej. Se dejó configurado el acceso remoto."></textarea></div>
    </div>
    <div class="dialog-foot"><button class="btn ghost" type="button" data-dialog-close>Cancelar</button><button class="btn pri" type="submit"><?= icon('send') ?>Enviar</button></div>
  </form>
</dialog>

<dialog id="dlg-no">
  <form data-demo-form="Reporte enviado: no se pudo completar (demostración).">
    <div class="dialog-head"><h2>No pude completar</h2><button class="icon-btn" type="button" data-dialog-close aria-label="Cerrar"><?= icon('x') ?></button></div>
    <div class="dialog-body">
      <div class="field"><label for="no-motivo">¿Qué pasó?</label><textarea class="textarea" id="no-motivo" placeholder="Ej. El encargado no estaba y no había llave." required></textarea></div>
      <div class="field"><label for="no-foto">Foto del lugar <span class="muted small">(opcional)</span></label><div class="media"><?= icon('camera') ?><span>Agregar foto con GPS</span></div></div>
      <div class="alert warn"><?= icon('alert') ?><span>El administrador recibirá el aviso y decidirá si se reprograma o se reasigna.</span></div>
    </div>
    <div class="dialog-foot"><button class="btn ghost" type="button" data-dialog-close>Cancelar</button><button class="btn danger" type="submit">Reportar</button></div>
  </form>
</dialog>

<?php fin(); ?>
