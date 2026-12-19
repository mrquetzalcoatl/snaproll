<?php
require __DIR__ . '/../app/guard.php';
inicio(['trabajador'], 'Hoy');

$mis = array_values(array_filter(asignaciones(), fn($a) => $a['trab'] === usuario_actual()));
$abiertas = array_values(array_filter($mis, fn($a) => !in_array(estado_vis($a), ['finalizada', 'cancelada'], true)));
usort($abiertas, fn($x, $y) => strcmp($x['limite'] ?? '9999-99-99', $y['limite'] ?? '9999-99-99'));
$destacada = $abiertas[0] ?? null;
$vencidas = count(array_filter($abiertas, fn($a) => estado_vis($a) === 'vencida'));
$proceso = count(array_filter($abiertas, fn($a) => estado_vis($a) === 'en_proceso'));
$enviadas = count(array_filter($mis, fn($a) => $a['estado'] === 'enviada'));

$h = (int)date('G');
$saludo = $h < 12 ? 'Buenos días' : ($h < 19 ? 'Buenas tardes' : 'Buenas noches');
?>

<div class="page-head">
  <div>
    <span class="eyebrow"><?= e(fecha_larga()) ?></span>
    <h1><?= $saludo ?>, <?= e(explode(' ', usuario_actual())[0]) ?></h1>
    <p class="sub"><?= count($abiertas) ? 'Tienes ' . count($abiertas) . ' trabajo' . (count($abiertas) === 1 ? '' : 's') . ' abierto' . (count($abiertas) === 1 ? '' : 's') . '.' : 'No tienes trabajos abiertos. Buen día.' ?></p>
  </div>
</div>

<?php if ($destacada): [$vTxt, $vCls] = vence_info($destacada['limite']); ?>
  <article class="hero">
    <span class="eyebrow"><?= estado_vis($destacada) === 'vencida' ? 'Atención · vencida' : 'Siguiente trabajo' ?></span>
    <h2><?= e($destacada['t']) ?></h2>
    <p class="addr"><?= icon('building') ?><?= e($destacada['empresa']) ?> · <?= e($destacada['lugar']) ?></p>
    <p class="addr mt-8"><?= icon('pin') ?><?= e($destacada['dir']) ?></p>
    <div class="row wrap mt-12"><?= badge(estado_vis($destacada)) ?><?= prio($destacada['prio']) ?><span class="chip"><?= icon('clock') ?><?= e($vTxt) ?></span></div>
    <div class="hero-actions">
      <a class="btn pri" href="detalle.php?id=<?= (int)$destacada['id'] ?>"><?= icon('arrow') ?>Abrir trabajo</a>
      <a class="btn" href="https://www.openstreetmap.org/search?query=<?= urlencode($destacada['dir']) ?>" target="_blank" rel="noopener"><?= icon('pin') ?>Cómo llegar</a>
    </div>
  </article>
<?php endif; ?>

<div class="kpis">
  <div class="kpi tone-info">
    <div class="k-top"><span class="k-ico"><?= icon('clipboard') ?></span></div>
    <div class="k-n"><?= count($abiertas) ?></div>
    <div class="k-l">Abiertos</div>
  </div>
  <div class="kpi <?= $vencidas ? 'tone-danger' : 'tone-ok' ?>">
    <div class="k-top"><span class="k-ico"><?= icon($vencidas ? 'alert' : 'check') ?></span></div>
    <div class="k-n"><?= $vencidas ?></div>
    <div class="k-l">Vencidos</div>
  </div>
  <div class="kpi <?= $enviadas ? 'tone-accent' : '' ?>">
    <div class="k-top"><span class="k-ico"><?= icon('send') ?></span></div>
    <div class="k-n"><?= $enviadas ?></div>
    <div class="k-l">Por revisar</div>
  </div>
  <div class="kpi">
    <div class="k-top"><span class="k-ico"><?= icon('clock') ?></span></div>
    <div class="k-n"><?= $proceso ?></div>
    <div class="k-l">En proceso</div>
  </div>
</div>

<?php if (!$abiertas): ?>
  <section class="card">
    <div class="empty"><?= icon('check') ?><b>Todo al día</b><span>No tienes trabajos pendientes. Si surge algo, repórtalo con el botón +.</span></div>
  </section>
<?php else: ?>
  <div class="between mb-12">
    <h2 style="font-size:15px;font-weight:650">Tu día</h2>
    <a class="link" href="asignaciones.php">Ver todas <?= icon('right', 'i-sm') ?></a>
  </div>
  <div class="grid">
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
          <span class="row small muted" style="min-width:0;overflow:hidden"><?= icon('pin', 'i-sm') ?><span style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis"><?= e($a['dir']) ?></span></span>
          <span class="due <?= $vCls ?>"><?= e($vTxt) ?></span>
        </div>
      </a>
    <?php endforeach; ?>
  </div>
<?php endif; ?>

<section class="card mt-16">
  <div class="card-head"><h2>Sin señal no pasa nada</h2><span class="chip ok"><?= icon('check') ?>Offline</span></div>
  <p class="muted small">La app guarda fotos y reportes en el teléfono. Cuando vuelve la conexión, se sincroniza solo.</p>
</section>

<?php fin(); ?>
