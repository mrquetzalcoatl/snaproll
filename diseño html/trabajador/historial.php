<?php
require __DIR__ . '/../app/guard.php';
inicio(['trabajador'], 'Historial');

$mis = array_values(array_filter(asignaciones(), fn($a) => $a['trab'] === usuario_actual() && in_array($a['estado'], ['finalizada', 'enviada', 'no_completada', 'cancelada'], true)));
usort($mis, fn($x, $y) => strcmp($y['limite'] ?? $y['creado'], $x['limite'] ?? $x['creado']));
$fin = count(array_filter($mis, fn($a) => $a['estado'] === 'finalizada'));
?>

<div class="page-head">
  <div>
    <span class="eyebrow">Mi trabajo</span>
    <h1>Historial</h1>
    <p class="sub"><?= count($mis) ?> trabajos reportados · <?= $fin ?> finalizados.</p>
  </div>
</div>

<?php if (!$mis): ?>
  <section class="card"><div class="empty"><?= icon('clock') ?><b>Sin historial todavía</b><span>Cuando reportes tu primer trabajo aparecerá aquí.</span></div></section>
<?php else: ?>
  <div class="timeline">
    <?php foreach ($mis as $a): $st = estado_vis($a); ?>
      <div class="tl-item <?= $st === 'finalizada' ? 'ok' : ($st === 'enviada' ? 'accent' : ($st === 'no_completada' ? 'danger' : '')) ?>">
        <div class="between">
          <a href="detalle.php?id=<?= (int)$a['id'] ?>"><b><?= e($a['t']) ?></b></a>
          <?= badge($st) ?>
        </div>
        <span><?= e($a['empresa']) ?> · <?= e(fecha_corta($a['limite'])) ?></span>
        <?php if ($a['ev']): ?><span class="row small muted mt-8"><?= icon('image', 'i-sm') ?><?= (int)$a['ev'] ?> evidencias con GPS</span><?php endif; ?>
      </div>
    <?php endforeach; ?>
  </div>
<?php endif; ?>

<?php fin(); ?>
