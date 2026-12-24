use strict;
use warnings;

use Test::More;

use Archive::Tar;
use File::Copy;
use File::Path qw(make_path);
use File::Spec::Functions qw(catfile);
use File::Temp ();

use lib qw(t/lib);
use Local::utils;

my $class = 'CPAN::Mini::Inject';
use_ok $class or BAIL_OUT( "Could not load $class: $@" );
can_ok $class, 'remove';

my $sources = catfile qw(t local mymodules);
my $dist    = 'R/RW/RWSTAUNER/Dist-Metadata-Test-MetaFile-2.2.tar.gz';
my $other   = 'R/RJ/RJBS/CPAN-Mini-0.17.tar.gz';

# a repository with two distributions, and a MiniCPAN with an index
sub setup {
	my %config = map { $_ => File::Temp::tempdir(CLEANUP=>1) } qw(local repository);
	my $mcpi = $class->new->loadcfg( write_config( %config ) )->parsecfg;

	$mcpi->add(
		authorid => 'RWSTAUNER',
		file     => catfile( $sources, 'Dist-Metadata-Test-MetaFile-2.2.tar.gz' ),
		);
	$mcpi->add(
		module   => 'CPAN::Mini',
		version  => '0.17',
		authorid => 'RJBS',
		file     => catfile( $sources, 'CPAN-Mini-0.17.tar.gz' ),
		);
	$mcpi->writelist;

	make_path( catfile $config{local}, 'modules' );
	my $index = catfile $config{local}, 'modules', '02packages.details.txt.gz';
	copy( catfile( qw(t local CPAN modules 02packages.details.txt.gz.original) ), $index )
		or die "Could not copy index: $!";

	return ( $mcpi, $index, sub { catfile $config{repository}, qw(authors id), split m{/}, $_[0] } );
	}

# the distributions in the modulelist file
sub listed {
	my( $mcpi ) = @_;
	my %files = map { (split)[2] => 1 } @{ $mcpi->readlist->{modulelist} || [] };
	return [ sort keys %files ];
	}

subtest 'remove a distribution' => sub {
	my( $mcpi, $index, $path ) = setup();
	is_deeply listed( $mcpi ), [ $other, $dist ], 'both distributions are in the modulelist';

	is $mcpi->remove( file => $dist ), $mcpi, 'remove returns the object';
	$mcpi->writelist;

	is_deeply listed( $mcpi ), [ $other ], 'only the other distribution is in the modulelist';
	ok ! -e $path->( $dist ), 'its file is gone';
	ok -e $path->( $other ), 'the other file is still there';
	is( ( stat $index )[9], 0, 'the next update will get a new index' );
	};

subtest 'its file is already gone' => sub {
	my( $mcpi, $index, $path ) = setup();
	ok unlink( $path->( $dist ) ), 'deleted the file';

	ok eval { $mcpi->remove( file => $dist )->writelist }, 'remove finishes' or diag $@;
	is_deeply listed( $mcpi ), [ $other ], 'only the other distribution is in the modulelist';
	};

subtest 'it has no modules in the modulelist' => sub {
	my( $mcpi, $index, $path ) = setup();
	my $old = $dist =~ s/2\.2/2.1/r;
	ok copy( $path->( $dist ), $path->( $old ) ), 'added a file';

	ok eval { $mcpi->remove( file => $old )->writelist }, 'remove finishes' or diag $@;
	ok ! -e $path->( $old ), 'its file is gone';
	is_deeply listed( $mcpi ), [ $other, $dist ], 'the modulelist is the same';
	};

subtest 'remove everything' => sub {
	my( $mcpi ) = setup();
	$mcpi->remove( file => $_ )->writelist for $dist, $other;
	is_deeply listed( $mcpi ), [], 'the modulelist is empty';
	ok ! eval { $mcpi->remove( file => $dist ) }, 'nothing left to remove';
	like $@, qr/\Q$dist\E> is not in the repository/, 'the error says so';
	};

# make a distribution with these modules and add it
sub add_dist {
	my( $mcpi, $author, $name, %modules ) = @_;
	my $file = catfile( File::Temp::tempdir(CLEANUP=>1), "$name.tar.gz" );

	my $tar = Archive::Tar->new;
	foreach my $module ( sort keys %modules ) {
		my $path    = "$name/lib/" . ( $module =~ s{::}{/}gr ) . '.pm';
		my $version = defined $modules{$module} ? "our \$VERSION = '$modules{$module}';\n" : '';
		$tar->add_data( $path, "package $module;\n${version}1;\n" );
		}
	$tar->write( $file, COMPRESS_GZIP ) or die $tar->error;

	$mcpi->add( authorid => $author, file => $file );
	}

# module => 'version file', for the modulelist file
sub modules {
	my( $mcpi ) = @_;
	return { map { my @f = split; $f[0] => "$f[1] $f[2]" } @{ $mcpi->readlist->{modulelist} || [] } };
	}

subtest 'go back to an older version' => sub {
	my( $mcpi, $index, $path ) = setup();
	my $before = modules( $mcpi );

	# v1.10.0 is higher than v1.9.0, but not as a string
	add_dist( $mcpi, 'LOCAL', 'Foo-1.0',  'Foo' => 'v1.0.0', 'Foo::Old' => 'v1.0.0' );
	add_dist( $mcpi, 'LOCAL', 'Foo-1.10', 'Foo' => 'v1.10.0' );
	add_dist( $mcpi, 'OTHER', 'Foo-1.9',  'Foo' => 'v1.9.0', 'Foo::Bar' => undef );
	add_dist( $mcpi, 'LOCAL', 'Foo-2.0',  'Foo' => 'v2.0.0', 'Foo::Bar' => 'v2.0.0', 'Foo::New' => 'v2.0.0' );
	$mcpi->writelist;

	$mcpi->remove( file => 'L/LO/LOCAL/Foo-2.0.tar.gz' )->writelist;
	is_deeply modules( $mcpi ), {
		%$before,
		'Foo'      => 'v1.10.0 L/LO/LOCAL/Foo-1.10.tar.gz',
		'Foo::Bar' => 'undef O/OT/OTHER/Foo-1.9.tar.gz',
		'Foo::Old' => 'v1.0.0 L/LO/LOCAL/Foo-1.0.tar.gz',
		}, 'each module has its highest version that is left';

	$mcpi->remove( file => 'L/LO/LOCAL/Foo-1.0.tar.gz' )->writelist;
	is modules( $mcpi )->{'Foo'}, 'v1.10.0 L/LO/LOCAL/Foo-1.10.tar.gz', 'removing an even older one does not matter';
	ok ! exists modules( $mcpi )->{'Foo::Old'}, 'a module with no other version is gone';
	};

subtest 'older files are damaged' => sub {
	my( $mcpi, $index, $path ) = setup();
	add_dist( $mcpi, 'LOCAL', "Foo-$_", 'Foo' => $_ ) for qw(1.0 1.1 1.2);

	foreach my $name ( qw(Foo-1.1.tar.gz Foo-1.1.zip) ) {
		open my $fh, '>', $path->( "L/LO/LOCAL/$name" ) or die $!;
		print {$fh} "This is not an archive\n";
		close $fh;
		}

	my @warnings;
	{
	local $SIG{__WARN__} = sub { push @warnings, @_ };
	ok eval { $mcpi->remove( file => 'L/LO/LOCAL/Foo-1.2.tar.gz' )->writelist }, 'remove finishes' or diag $@;
	}
	ok scalar( grep { m{cannot read <.*Foo-1\.1\.zip>} } @warnings ), 'warned about a file that causes an error';
	is modules( $mcpi )->{'Foo'}, '1.0 L/LO/LOCAL/Foo-1.0.tar.gz', 'used the good one';
	};

subtest 'the MiniCPAN has no index'
 => sub {
	my( $mcpi, $index ) = setup();
	unlink $index;
	ok eval { $mcpi->remove( file => $dist ) }, 'remove finishes' or diag $@;
	ok ! -e $index, 'there is still no index';
	};

subtest 'bad files' => sub {
	my( $mcpi, $index, $path ) = setup();
	my $mtime = ( stat $index )[9];

	my @table = (
		[ 'no file',             undef,                      qr/required option not specified: file/ ],
		[ 'unknown file',        'R/RJ/RJBS/Nope-1.tar.gz',  qr/is not in the repository/ ],
		[ 'only the name',       'CPAN-Mini-0.17.tar.gz',    qr/is not in the repository/ ],
		[ 'a directory',         'R/RJ/RJBS',                qr/is not in the repository/ ],
		[ 'outside authors/id',  '../../modulelist',         qr/is not in the repository/ ],
		[ 'starts with ./',      "./$dist",                  qr/is not in the repository/ ],
		[ 'doubled slash',       $dist =~ s{/}{//}r,         qr/is not in the repository/ ],
		[ 'goes up and back',    $dist =~ s{/}{/../R/}r,     qr/is not in the repository/ ],
		[ 'wrong case',          lc $dist,                   qr/is not in the repository/ ],
		);
	foreach my $row ( @table ) {
		my( $label, $file, $error ) = @$row;
		ok ! eval { $mcpi->remove( file => $file ) }, "$label: remove dies";
		like $@, $error, "$label: error message";
		}

	is_deeply listed( $mcpi ), [ $other, $dist ], 'the modulelist is the same';
	ok -e $path->( $_ ), "$_ is still there" for $dist, $other;
	is( ( stat $index )[9], $mtime, 'the index is the same' );
	};

done_testing();
