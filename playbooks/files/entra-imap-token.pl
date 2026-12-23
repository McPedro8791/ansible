#!/usr/bin/perl
# Fetches an app-only access token (client credentials) from Entra ID and writes it to a file.
# imapsync calls it before every login (--oauthrefreshcmd1), so a sync may run longer than a token lives.
# Prints nothing on success: imapsync copies the output into its log.
# Usage: entra-imap-token.pl <credentials.json> <token file>
use strict;
use warnings;
use JSON;
use LWP::UserAgent;

my ( $cred_file, $token_file ) = @ARGV;
die "usage: $0 <credentials.json> <token file>\n" unless defined $token_file;

open my $in, '<', $cred_file or die "cannot read $cred_file: $!\n";
my $cred = decode_json( do { local $/; <$in> } );
close $in;

my $ua  = LWP::UserAgent->new( timeout => 30, env_proxy => 1 );
my $res = $ua->post( $cred->{token_url}, {
    grant_type    => 'client_credentials',
    client_id     => $cred->{client_id},
    client_secret => $cred->{client_secret},
    scope         => 'https://outlook.office365.com/.default',
} );
my $body = eval { decode_json( $res->decoded_content ) } || {};
if ( !$res->is_success || !$body->{access_token} ) {
    my $why = $body->{error_description} || $body->{error} || 'no access_token in the answer';
    die 'Entra ID gave no token: ' . $res->status_line . " - $why\n";
}

umask 0077;
open my $out, '>', "$token_file.new" or die "cannot write $token_file.new: $!\n";
print {$out} "$body->{access_token}\n";
close $out or die "cannot write $token_file.new: $!\n";
rename "$token_file.new", $token_file or die "cannot write $token_file: $!\n";
