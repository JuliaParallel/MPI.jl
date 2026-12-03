include("common.jl")
using Libdl

MPI.Init()

# initialise communicator variables
comm = MPI.COMM_WORLD
comm_rank = MPI.Comm_rank(comm)
comm_size = MPI.Comm_size(comm) 

# cartesian comunicator topology
comm_cart = MPI.Cart_create(comm, (comm_size,); periodic=(true,), reorder=false)
src_rank, dest_rank = MPI.Cart_shift(comm_cart, 0, -1)

expected = fill(Float64((comm_rank + 1) % comm_size), 3)

# MPI_Isendrecv is an MPI 4.0 procedure, and some libraries (e.g. MPItrampoline) do not
# provide it even when they advertise MPI 4.
has_isendrecv =
    !isnothing(Libdl.dlsym(MPI.API.libmpi_handle, :MPI_Isendrecv; throw_error=false))

# MPICH before 5.1 leaves the status from MPI_Isendrecv unset, so its fields may hold any
# value (pmodels/mpich#8005). Libraries built on MPICH report the MPICH version in their
# version string (MPIABI_jll, MPItrampoline); Intel MPI is built on MPICH but does not.
function isendrecv_status_unset()
    m = match(r"MPICH Version:\s+(\d+\.\d+(?:\.\d+)?)", MPI.MPI_LIBRARY_VERSION_STRING)
    m !== nothing && return VersionNumber(m.captures[1]) < v"5.1"
    return MPI.MPI_LIBRARY == "IntelMPI"
end

sendbuf = Float64[comm_rank, comm_rank, comm_rank]
recvbuf = Float64[       -1,        -1,        -1]

if has_isendrecv
    req = MPI.Isendrecv!(sendbuf, recvbuf, comm_cart;
            dest=dest_rank, sendtag=10, source=src_rank, recvtag=10)

    @test req isa MPI.Request
    @test !isnothing(req.buffer)

    status = MPI.Wait(req, MPI.Status)

    status_unset = isendrecv_status_unset()
    @test MPI.Get_source(status) == src_rank skip=status_unset
    @test MPI.Get_tag(status) == 10 skip=status_unset
    @test MPI.Get_count(status, Float64) == length(recvbuf) skip=status_unset
    @test recvbuf == expected
else
    @test_throws MPI.FeatureLevelError MPI.Isendrecv!(sendbuf, recvbuf, comm_cart;
            dest=dest_rank, sendtag=10, source=src_rank, recvtag=10)
end

# blocking Sendrecv! gives the same result
a = Float64[comm_rank, comm_rank, comm_rank]
b = Float64[       -1,        -1,        -1]
MPI.Sendrecv!(a, b, comm_cart;
        dest=dest_rank, sendtag=11, source=src_rank, recvtag=11)
@test b == expected

MPI.Finalize()
