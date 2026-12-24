use strict;
use warnings;

use Test::More;

use File::Path qw(make_path);
use File::Spec::Functions qw(catfile);
use File::Temp ();

use lib qw(t/lib);
use Local::utils;

my $script = catfile qw(bin mcpani);
my $name   = 'Dist-Metadata-Test-MetaFile-2.2.tar.gz';
my $dist   = catfile qw(t local mymodules), $name;
my $path   = "R/RW/RWSTAUNER/$name";
my @add    = ( qw(--add --authorid RWSTAUNER --file), $dist );

# never use a real config
$ENV{HOME} = File::Temp::tempdir(CLEANUP=>1);
delete $ENV{MCPANI_CONFIG};

# run mcpani, and return its exit code and what it output
sub mcpani {
	my( @args ) = @_;
	my $output = File::Temp->new;

	open my $stdout, '>&', \*STDOUT or die "Could not save STDOUT: $!";
	open my $stderr, '>&', \*STDERR or die "Could not save STDERR: $!";
	open STDOUT, '>', $output->filename or die "Could not redirect STDOUT: $!";
	open STDERR, '>&', \*STDOUT or die "Could not redirect STDERR: $!";
	my $rc = system $^X, ( map { "-I$_" } @INC ), $script, @args;
	open STDOUT, '>&', $stdout or die "Could not restore STDOUT: $!";
	open STDERR, '>&', $stderr or die "Could not restore STDERR: $!";

	open my $fh, '<', $output->filename or die "Could not read output: $!";
	return ( $rc >> 8, join '', <$fh> );
	}

sub new_config {
	my %config = map { $_ => File::Temp::tempdir(CLEANUP=>1) } qw(local repository);
	$config{file} = write_config( %config );
	return \%config;
	}

sub has_dist {
	my( $dir ) = @_;
	return -e catfile $dir, qw(authors id), split m{/}, $path;
	}

subtest '--repository' => sub {
	my $config = new_config();
	my $other  = File::Temp::tempdir(CLEANUP=>1);
	local $ENV{MCPANI_CONFIG} = $config->{file};

	my( $exit, $output ) = mcpani( @add, '--repository', $other );
	is $exit, 0, '--add works' or diag $output;
	ok has_dist( $other ), 'the distribution is in that repository';
	ok -e catfile( $other, 'modulelist' ), 'so is the modulelist';
	ok ! has_dist( $config->{repository} ), 'it is not in the repository from the config';

	( $exit, $output ) = mcpani( '--inject', '--repository', $other );
	is $exit, 0, '--inject works' or diag $output;
	ok has_dist( $config->{local} ), 'the distribution is in the MiniCPAN';

	( $exit, $output ) = mcpani( '--remove', '--file', $path, '--repository', $other );
	is $exit, 0, '--remove works' or diag $output;
	ok ! has_dist( $other ), 'the distribution is gone from that repository';
	};

subtest '--local' => sub {
	my $config = new_config();
	my $other  = File::Temp::tempdir(CLEANUP=>1);
	local $ENV{MCPANI_CONFIG} = $config->{file};
	my $index = catfile $other, 'modules', '02packages.details.txt.gz';

	my( $exit, $output ) = mcpani( @add );
	is $exit, 0, '--add works' or diag $output;

	( $exit, $output ) = mcpani( '--inject', '--local', $other );
	is $exit, 0, '--inject works' or diag $output;
	ok has_dist( $other ), 'the distribution is in that MiniCPAN';
	ok -e $index, 'so is the index';
	ok ! -e catfile( $config->{local}, 'modules' ), 'the MiniCPAN from the config has no index';
	ok ! has_dist( $config->{local} ), 'or distribution';

	( $exit, $output ) = mcpani( '--remove', '--file', $path, '--local', $other );
	is $exit, 0, '--remove works' or diag $output;
	is( ( stat $index )[9], 0, 'the next update of that MiniCPAN will get a new index' );
	};

subtest '--local instead of an unwritable MiniCPAN' => sub {
	my $config = write_config( local => catfile( $ENV{HOME}, 'missing' ), remote => 'http://localhost:1/' );
	my $other  = File::Temp::tempdir(CLEANUP=>1);

	my( $exit, $output ) = mcpani( '--mirror', '--config', $config, '--local', $other );
	unlike $output, qr/is not writable/, '--mirror does not check the MiniCPAN from the config';
	like $output, qr/unable to connect/, 'it gets as far as trying the remote';
	};

subtest '--config'
 => sub {
	my( $config, $other ) = ( new_config(), new_config() );
	local $ENV{MCPANI_CONFIG} = $config->{file};

	my( $exit, $output ) = mcpani( @add, '--config', $other->{file} );
	is $exit, 0, '--add works' or diag $output;
	ok has_dist( $other->{repository} ), 'it used the config from the command line';
	ok ! has_dist( $config->{repository} ), 'it did not use the one from the environment';

	my $third = File::Temp::tempdir(CLEANUP=>1);
	( $exit, $output ) = mcpani( @add, '--config', $config->{file}, '--repository', $third );
	is $exit, 0, '--add works with both options' or diag $output;
	ok has_dist( $third ), '--repository wins over the config';
	ok ! has_dist( $config->{repository} ), 'it is not in the repository from the config';
	};

subtest 'missing --config file' => sub {
	my $config = new_config();
	local $ENV{MCPANI_CONFIG} = $config->{file};

	my( $exit, $output ) = mcpani( @add, '--config', catfile( $config->{local}, 'missing' ) );
	isnt $exit, 0, '--add fails';
	like $output, qr/Could not read file/, 'the error says why';
	ok ! has_dist( $config->{repository} ), 'it did not use another config';
	};

subtest 'missing repository' => sub {
	my $missing = catfile $ENV{HOME}, 'missing';
	my @remote  = qw(--remote http://localhost:1/);

	foreach my $command ( qw(--inject --update) ) {
		my $config = new_config();
		local $ENV{MCPANI_CONFIG} = $config->{file};

		my( $exit, $output ) = mcpani( $command, @remote, '--repository', $missing );
		isnt $exit, 0, "$command fails";
		like $output, qr/cannot read repository <\Q$missing\E>/, 'the error says why';
		unlike $output, qr/unable to contact/, 'it stops before it tries the remote';
		ok ! -e catfile( $config->{local}, 'modules' ), 'it does not change the MiniCPAN';
		}

	my $config     = new_config();
	my $bad_config = write_config( local => $config->{local}, repository => $missing );
	my( $exit, $output ) = mcpani( '--inject', '--config', $bad_config );
	isnt $exit, 0, '--inject fails for a missing repository in the config';
	like $output, qr/cannot read repository <\Q$missing\E>/, 'the error says why';

	( $exit, $output ) = mcpani( '--update', @remote, '--config', $config->{file} );
	like $output, qr/unable to contact/, '--update tries the remote if the repository is there';
	};

done_testing();
