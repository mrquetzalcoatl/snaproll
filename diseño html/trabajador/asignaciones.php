<?php
require __DIR__ . '/../app/guard.php';
inicio(['trabajador'], 'Mis tareas');

$mis = array_values(array_filter(asignaciones(), fn($a) => $a['trab'] === usuario_actual()));
$abiertas = array_values(array_filter($mis, fn($a) => !in_array(estado_vis($a), ['finalizada', 'cancelada'], true)));
$cerradas = array_values(array_filter($mis, fn($a) => in_array(estado_vis($a), ['finalizada', 'enviada', 'no_completada', 'cancelada'], true)));
usort($abiertas, fn($x, $y) => strcmp($x['limite'] ?? '9999-99-99', $y['limite'] ?? '9999-99-99'));
?>

<div class="page-head">
  <div>
    <span class="eyebrow">Mi trabajo</span>
    <h1>Asignaciones</h1>
    <p class="sub">Solo ves lo que tienes asignado.</p>
  </div>
</div>

<div class="tabs-nav" data-tab-group="mis-tareas">
  <button type="button" class="on" data-tab="mt-abiertas">Abiertas <span class="count"><?= count($abiertas) ?></span></button>
  <button type="button" data-tab="mt-cerradas">Historial <span class="count"><?= count($cerradas) ?></span></button>
</div>

<div data-tab-panels="mis-tareas">
  <section id="mt-abiertas" data-tab-panel class="grid">
    <?php foreach ($abiertas as $a): [$vTxt, $vCls] = vence_info($a['limite']); ?>
      <a class="card" href="detalle.php?id=<?= (int)$a['id'] ?>" style="display:block">
        <div class="between" style="align-items:flex-start">
          <div class="grow">
            <b style="font-size:14px;font-weight:650"><?= e($a['t']) ?></b>
            <p class="t-sub" style="margin-top:3px"><?= e($a['empresa']) ?> · <?= e($a['lugar']) ?></p>
          </div>
          <?= badge(estado_vis($a)) ?>
        </div>
        <div class="between mt-12">
          <span class="row wrap"><?= prio($a['prio']) ?><span class="chip"><?= icon('image') ?><?= (int)$a['ev'] ?> fotos</span></span>
          <span class="due <?= $vCls ?>"><?= e($vTxt) ?></span>
        </div>
      </a>
    <?php endforeach; ?>
    <?php if (!$abiertas): ?><div class="card empty"><?= icon('check') ?><b>Nada abierto</b><span>No tienes trabajos pendientes por ahora.</span></div><?php endif; ?>
  </section>

  <section id="mt-cerradas" data-tab-panel class="grid" hidden>
    <?php foreach ($cerradas as $a): ?>
      <a class="card" href="detalle.php?id=<?= (int)$a['id'] ?>" style="display:block">
        <div class="between" style="align-items:flex-start">
          <div class="grow">
            <b style="font-size:14px;font-weight:650"><?= e($a['t']) ?></b>
            <p class="t-sub" style="margin-top:3px"><?= e($a['empresa']) ?> · <?= e(fecha_corta($a['limite'])) ?></p>
          </div>
          <?= badge(estado_vis($a)) ?>
        </div>
      </a>
    <?php endforeach; ?>
    <?php if (!$cerradas): ?><div class="card empty"><?= icon('clock') ?><b>Sin historial</b><span>Aquí aparecerán los trabajos que ya reportaste.</span></div><?php endif; ?>
  </section>
</div>

<?php fin(); ?>
