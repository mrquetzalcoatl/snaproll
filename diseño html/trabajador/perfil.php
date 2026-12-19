<?php
require __DIR__ . '/../app/guard.php';
inicio(['trabajador'], 'Mi perfil');
$mis = array_filter(asignaciones(), fn($a) => $a['trab'] === usuario_actual());
$fin = count(array_filter($mis, fn($a) => $a['estado'] === 'finalizada'));
?>

<div class="page-head">
  <div>
    <span class="eyebrow">Cuenta</span>
    <h1>Mi perfil</h1>
  </div>
</div>

<section class="card mb-16">
  <div class="row">
    <span class="avatar lg"><?= e(ini(usuario_actual())) ?></span>
    <div class="grow">
      <b style="font-size:16px"><?= e(usuario_actual()) ?></b>
      <p class="t-sub">Trabajador de campo</p>
    </div>
    <span class="badge b-finalizada">Activo</span>
  </div>
  <hr class="sep">
  <dl class="kv">
    <dt>Usuario</dt><dd class="mono">luis.m</dd>
    <dt>Trabajos</dt><dd><?= count($mis) ?> asignados · <?= $fin ?> finalizados</dd>
    <dt>Último acceso</dt><dd>Hoy, <?= date('H:i') ?></dd>
  </dl>
</section>

<section class="card mb-16">
  <div class="card-head"><h2>Este teléfono</h2><span class="chip ok"><?= icon('check') ?>Conectado</span></div>
  <div class="list">
    <div class="list-item">
      <span class="li-ico accent"><?= icon('phone') ?></span>
      <span class="li-main"><b>iPhone 14</b><span>iOS 18.1 · SnapRoll 1.2.0</span></span>
    </div>
    <div class="list-item">
      <span class="li-ico ok"><?= icon('wifi') ?></span>
      <span class="li-main"><b>Sincronización</b><span>Todo lo pendiente ya se envió</span></span>
    </div>
    <div class="list-item">
      <span class="li-ico"><?= icon('pin') ?></span>
      <span class="li-main"><b>Ubicación</b><span>Solo mientras tienes un trabajo abierto</span></span>
    </div>
  </div>
</section>

<div class="alert warn mb-16"><?= icon('key') ?><span>La contraseña la asigna el administrador. Si la olvidaste, pídele que la restablezca.</span></div>

<a class="btn block mb-8" href="<?= BASE ?>/ajustes.php"><?= icon('settings') ?>Ajustes y apariencia</a>
<a class="btn danger block" href="<?= BASE ?>/index.php?salir=1"><?= icon('logout') ?>Cerrar sesión</a>

<p class="muted small mt-16" style="text-align:center">SnapRoll by <?= EMPRESA ?> · v0.3 · Prototipo de diseño</p>

<?php fin(); ?>
