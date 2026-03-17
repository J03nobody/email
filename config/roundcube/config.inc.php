<?php
// Roundcube configuration
// https://github.com/roundcube/roundcubemail/wiki/Configuration

$config = [];

// ─── Database ────────────────────────────────────────────────────
$config['db_dsnw'] = 'sqlite:////var/roundcube/db/roundcube.db?mode=0640';

// ─── IMAP ────────────────────────────────────────────────────────
$config['default_host']  = 'ssl://dovecot';
$config['default_port']  = 993;
$config['imap_conn_options'] = [
    'ssl' => [
        'verify_peer'       => false,
        'verify_peer_name'  => false,
    ],
];

// ─── SMTP ────────────────────────────────────────────────────────
$config['smtp_server']   = 'tls://postfix';
$config['smtp_port']     = 587;
$config['smtp_user']     = '%u';
$config['smtp_pass']     = '%p';
$config['smtp_conn_options'] = [
    'ssl' => [
        'verify_peer'       => false,
        'verify_peer_name'  => false,
    ],
];

// ─── UI ──────────────────────────────────────────────────────────
$config['support_url']   = '';
$config['product_name']  = 'Webmail';
$config['skin']          = 'elastic';

// ─── Security ────────────────────────────────────────────────────
$config['des_key']       = getenv('ROUNDCUBE_DES_KEY') ?: 'CHANGE_THIS_TO_RANDOM_KEY';
$config['ip_check']      = true;
$config['enable_installer'] = false;

// ─── Features ────────────────────────────────────────────────────
$config['show_images']            = 0;  // 0=never, 1=from trusted, 2=always
$config['mime_param_folding']     = 1;
$config['login_autocomplete']     = 2;
$config['identities_level']       = 0;
$config['auto_create_user']       = true;

// ─── Plugins ─────────────────────────────────────────────────────
$config['plugins'] = [
    'archive',
    'zipdownload',
    'managesieve',
    'markasjunk',
];

// ManageSieve (server-side filter rules)
$config['managesieve_host']   = 'dovecot';
$config['managesieve_port']   = 4190;
$config['managesieve_usetls'] = false;
